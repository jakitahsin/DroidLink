import android.accessibilityservice.AccessibilityService;
import android.accessibilityservice.AccessibilityServiceInfo;
import android.app.UiAutomation;
import android.os.HandlerThread;
import android.os.IBinder;
import android.os.Looper;
import android.os.SystemClock;
import android.util.Base64;
import android.view.InputDevice;
import android.view.KeyEvent;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.accessibility.AccessibilityWindowInfo;

import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Locale;

/**
 * Presses Answer or Decline for a ringing call, like a finger would, then ends.
 *
 * Android only lets its own phone app answer calls directly. Every other calling app offers buttons
 * in its notification, so this looks for that button on the screen, or else in the notification list.
 * It runs with ADB's rights and is not installed on the phone.
 *
 * Arguments: package of the calling app, "answer" or "decline", then the button, the other button
 * and the caller in Base64.
 */
public final class CallButton {
    private static final String SYSTEM = "com.android.systemui";

    private final UiAutomation automation;
    private static final List<String> ANSWER = Arrays.asList("answer", "accept", "উত্তর", "গ্রহণ", "ধরুন");
    private static final List<String> DECLINE = Arrays.asList("decline", "reject", "প্রত্যাখ্যান", "বাতিল", "কেটে");

    private final List<String> words, otherWords;
    private final String app, button, otherButton, caller;

    private CallButton(UiAutomation automation, String[] args) {
        this.automation = automation;
        app = args[0];
        boolean answers = args[1].equals("answer");
        words = answers ? ANSWER : DECLINE;
        otherWords = answers ? DECLINE : ANSWER;
        button = decode(args[2]);
        otherButton = decode(args[3]);
        caller = decode(args[4]);
    }

    public static void main(String[] args) {
        boolean pressed = false;
        try {
            Looper.prepareMainLooper();
            pressed = new CallButton(connect(), args).run();
        } catch (Throwable error) {
            error.printStackTrace();
        }
        System.out.println(pressed ? "pressed" : "not found");
        System.exit(pressed ? 0 : 1);
    }

    /** The same way Android's own `uiautomator` command connects. */
    private static UiAutomation connect() throws Exception {
        HandlerThread thread = new HandlerThread("CallButton");
        thread.start();
        Class<?> connection = Class.forName("android.app.UiAutomationConnection");
        UiAutomation automation = UiAutomation.class
                .getDeclaredConstructor(Looper.class, Class.forName("android.app.IUiAutomationConnection"))
                .newInstance(thread.getLooper(), connection.getDeclaredConstructor().newInstance());
        // Without the flag, Android would switch off the user's accessibility services meanwhile.
        UiAutomation.class.getDeclaredMethod("connect", int.class)
                .invoke(automation, UiAutomation.FLAG_DONT_SUPPRESS_ACCESSIBILITY_SERVICES);
        AccessibilityServiceInfo info = automation.getServiceInfo();
        info.flags |= AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS
                | AccessibilityServiceInfo.FLAG_INCLUDE_NOT_IMPORTANT_VIEWS;
        automation.setServiceInfo(info);
        return automation;
    }

    private boolean run() throws Exception {
        // On a locked phone, the app shows the call on the whole screen. Opening the list would cover it.
        if (isLocked()) return pressWithin(2500);
        if (pressWithin(600)) return true;
        wake();
        automation.performGlobalAction(AccessibilityService.GLOBAL_ACTION_NOTIFICATIONS);
        boolean pressed = pressWithin(3000);
        Runtime.getRuntime().exec(new String[] {"cmd", "statusbar", "collapse"}).waitFor();
        return pressed;
    }

    private static boolean isLocked() throws Exception {
        IBinder window = (IBinder) Class.forName("android.os.ServiceManager")
                .getMethod("getService", String.class).invoke(null, "window");
        Object manager = Class.forName("android.view.IWindowManager$Stub")
                .getMethod("asInterface", IBinder.class).invoke(null, window);
        return (boolean) manager.getClass().getMethod("isKeyguardLocked").invoke(manager);
    }

    private void wake() {
        long now = SystemClock.uptimeMillis();
        for (int action : new int[] {KeyEvent.ACTION_DOWN, KeyEvent.ACTION_UP}) {
            automation.injectInputEvent(new KeyEvent(
                    now, now, action, KeyEvent.KEYCODE_WAKEUP, 0, 0, -1, 0, 0, InputDevice.SOURCE_KEYBOARD), true);
        }
    }

    private boolean pressWithin(long milliseconds) {
        long end = SystemClock.uptimeMillis() + milliseconds;
        do {
            for (AccessibilityWindowInfo window : automation.getWindows()) {
                AccessibilityNodeInfo root = window.getRoot();
                if (root != null && isExpected(root.getPackageName())
                        && (press(root) || app.contentEquals(root.getPackageName()) && pressSimilar(root))) return true;
            }
            SystemClock.sleep(100);
        } while (SystemClock.uptimeMillis() < end);
        return false;
    }

    /** Other apps can show the same words, so only the calling app and the notifications count. */
    private boolean isExpected(CharSequence name) {
        return name != null && (SYSTEM.contentEquals(name) || app.contentEquals(name));
    }

    private boolean press(AccessibilityNodeInfo root) {
        List<AccessibilityNodeInfo> found = new ArrayList<>();
        collect(root, button, found);
        for (AccessibilityNodeInfo node : found) {
            // Two calls can ring at once. Then only the one with the right caller counts.
            if (found.size() > 1 && !isBesideCaller(node)) continue;
            if (click(node)) return true;
        }
        return false;
    }

    /** An app's own call screen can use other words than its notification, such as "Swipe up to accept". */
    private boolean pressSimilar(AccessibilityNodeInfo node) {
        if (node == null) return false;
        if (node.isVisibleToUser() && (isSimilar(node.getText()) || isSimilar(node.getContentDescription())) && click(node)) return true;
        for (int i = 0; i < node.getChildCount(); i++) if (pressSimilar(node.getChild(i))) return true;
        return false;
    }

    private boolean isSimilar(CharSequence value) {
        if (value == null || value.length() > 40) return false;
        String text = value.toString().toLowerCase(Locale.ROOT);
        return words.stream().anyMatch(text::contains) && otherWords.stream().noneMatch(text::contains)
                && !text.contains("message");
    }

    private static boolean click(AccessibilityNodeInfo node) {
        AccessibilityNodeInfo target = node;
        for (int i = 0; i < 3 && target != null && !target.isClickable(); i++) target = target.getParent();
        return target != null && target.isClickable() && target.isEnabled()
                && target.performAction(AccessibilityNodeInfo.ACTION_CLICK);
    }

    /** Looks at the smallest area around the button that also holds the call's other button. */
    private boolean isBesideCaller(AccessibilityNodeInfo node) {
        for (AccessibilityNodeInfo area = node.getParent(); area != null; area = area.getParent()) {
            List<AccessibilityNodeInfo> same = new ArrayList<>(), other = new ArrayList<>(), name = new ArrayList<>();
            collect(area, button, same);
            if (same.size() > 1) return false;
            collect(area, otherButton, other);
            collect(area, caller, name);
            if (!other.isEmpty() && !name.isEmpty()) return true;
        }
        return false;
    }

    private static void collect(AccessibilityNodeInfo node, String text, List<AccessibilityNodeInfo> found) {
        if (node == null || text.isEmpty()) return;
        if (node.isVisibleToUser() && (matches(node.getText(), text) || matches(node.getContentDescription(), text))) {
            found.add(node);
            return;
        }
        for (int i = 0; i < node.getChildCount(); i++) collect(node.getChild(i), text, found);
    }

    private static boolean matches(CharSequence value, String text) {
        return value != null && value.toString().trim().equalsIgnoreCase(text);
    }

    private static String decode(String value) {
        return new String(Base64.decode(value, Base64.DEFAULT), StandardCharsets.UTF_8).trim();
    }
}
