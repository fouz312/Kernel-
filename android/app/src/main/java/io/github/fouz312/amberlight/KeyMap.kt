package io.github.fouz312.amberlight

import android.content.Context
import android.text.InputType
import android.view.KeyEvent
import android.view.View
import android.view.inputmethod.BaseInputConnection
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection
import android.view.inputmethod.InputMethodManager

/** Translates Android keys into the key codes ("keysyms") that the VNC screen understands. */
object KeyMap {
    const val SHIFT = 0xFFE1
    const val CTRL = 0xFFE3
    const val ALT = 0xFFE9
    const val ESC = 0xFF1B
    const val TAB = 0xFF09
    const val ENTER = 0xFF0D
    const val BACKSPACE = 0xFF08
    const val DELETE = 0xFFFF
    const val LEFT = 0xFF51
    const val UP = 0xFF52
    const val RIGHT = 0xFF53
    const val DOWN = 0xFF54

    fun forChar(codePoint: Int): Int =
        if (codePoint in 0x20..0x7E || codePoint in 0xA0..0xFF) codePoint else 0x01000000 + codePoint

    fun needsShift(codePoint: Int): Boolean =
        codePoint in 'A'.code..'Z'.code || "~!@#$%^&*()_+{}|:\"<>?".indexOf(codePoint.toChar()) >= 0

    fun forAndroidKey(keyCode: Int, unicode: Int): Int? = when (keyCode) {
        KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_NUMPAD_ENTER -> ENTER
        KeyEvent.KEYCODE_DEL -> BACKSPACE
        KeyEvent.KEYCODE_FORWARD_DEL -> DELETE
        KeyEvent.KEYCODE_TAB -> TAB
        KeyEvent.KEYCODE_ESCAPE -> ESC
        KeyEvent.KEYCODE_DPAD_LEFT -> LEFT
        KeyEvent.KEYCODE_DPAD_UP -> UP
        KeyEvent.KEYCODE_DPAD_RIGHT -> RIGHT
        KeyEvent.KEYCODE_DPAD_DOWN -> DOWN
        KeyEvent.KEYCODE_PAGE_UP -> 0xFF55
        KeyEvent.KEYCODE_PAGE_DOWN -> 0xFF56
        KeyEvent.KEYCODE_MOVE_HOME -> 0xFF50
        KeyEvent.KEYCODE_MOVE_END -> 0xFF57
        KeyEvent.KEYCODE_INSERT -> 0xFF63
        KeyEvent.KEYCODE_SHIFT_LEFT -> SHIFT
        KeyEvent.KEYCODE_SHIFT_RIGHT -> 0xFFE2
        KeyEvent.KEYCODE_CTRL_LEFT -> CTRL
        KeyEvent.KEYCODE_CTRL_RIGHT -> 0xFFE4
        KeyEvent.KEYCODE_ALT_LEFT -> ALT
        KeyEvent.KEYCODE_ALT_RIGHT -> 0xFFEA
        KeyEvent.KEYCODE_META_LEFT -> 0xFFEB
        KeyEvent.KEYCODE_META_RIGHT -> 0xFFEC
        KeyEvent.KEYCODE_CAPS_LOCK -> 0xFFE5
        in KeyEvent.KEYCODE_F1..KeyEvent.KEYCODE_F12 -> 0xFFBE + (keyCode - KeyEvent.KEYCODE_F1)
        else -> if (unicode > 0) forChar(unicode) else null
    }
}

/**
 * An invisible view that receives the keys: the phone's on-screen keyboard and any real keyboard.
 * [onKey] is called with (pressed, keysym).
 */
class KeyCaptureView(context: Context, private val onKey: (Boolean, Int) -> Unit) : View(context) {
    init {
        isFocusable = true
        isFocusableInTouchMode = true
    }

    override fun onCheckIsTextEditor(): Boolean = true

    override fun onCreateInputConnection(outAttrs: EditorInfo): InputConnection {
        outAttrs.inputType = InputType.TYPE_CLASS_TEXT or
            InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD or
            InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
        outAttrs.imeOptions = EditorInfo.IME_FLAG_NO_FULLSCREEN or EditorInfo.IME_FLAG_NO_EXTRACT_UI
        return object : BaseInputConnection(this, false) {
            override fun commitText(text: CharSequence?, newCursorPosition: Int): Boolean {
                if (text != null) typeText(text)
                return true
            }

            override fun setComposingText(text: CharSequence?, newCursorPosition: Int): Boolean = true

            override fun deleteSurroundingText(beforeLength: Int, afterLength: Int): Boolean {
                for (i in 0 until maxOf(beforeLength, 1)) tap(KeyMap.BACKSPACE)
                return true
            }

            override fun sendKeyEvent(event: KeyEvent?): Boolean = event != null && dispatch(event)
        }
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean = event != null && dispatch(event)

    override fun onKeyUp(keyCode: Int, event: KeyEvent?): Boolean = event != null && dispatch(event)

    private fun dispatch(event: KeyEvent): Boolean {
        val unicode = event.getUnicodeChar(event.metaState and KeyEvent.META_SHIFT_ON)
        val sym = KeyMap.forAndroidKey(event.keyCode, unicode) ?: return false
        when (event.action) {
            KeyEvent.ACTION_DOWN -> onKey(true, sym)
            KeyEvent.ACTION_UP -> onKey(false, sym)
            else -> return false
        }
        return true
    }

    private fun tap(sym: Int) {
        onKey(true, sym)
        onKey(false, sym)
    }

    private fun typeText(text: CharSequence) {
        text.codePoints().forEach { cp ->
            when (cp) {
                '\n'.code -> tap(KeyMap.ENTER)
                '\t'.code -> tap(KeyMap.TAB)
                else -> {
                    val shift = KeyMap.needsShift(cp)
                    if (shift) onKey(true, KeyMap.SHIFT)
                    tap(KeyMap.forChar(cp))
                    if (shift) onKey(false, KeyMap.SHIFT)
                }
            }
        }
    }

    fun showKeyboard() {
        requestFocus()
        val imm = context.getSystemService(InputMethodManager::class.java)
        imm.showSoftInput(this, InputMethodManager.SHOW_IMPLICIT)
    }
}
