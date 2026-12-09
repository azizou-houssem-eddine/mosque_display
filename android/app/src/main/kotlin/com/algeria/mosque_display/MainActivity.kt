package com.algeria.mosque_display

import android.app.Dialog
import android.app.UiModeManager
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.StateListDrawable
import android.text.InputType
import android.util.TypedValue
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.view.Window
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.TextView
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.atomic.AtomicBoolean

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.algeria.mosque_display/tv_input"
    }

    private var activeDialog: Dialog? = null
    private var pendingResult: MethodChannel.Result? = null
    private var pendingSent: AtomicBoolean? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isTvDevice" -> result.success(isTelevisionOrNoTouch())
                    "openTextInput" -> {
                        val label = call.argument<String>("label") ?: ""
                        val initialText = call.argument<String>("initialText") ?: ""
                        val hint = call.argument<String>("hint") ?: ""
                        val maxLines = (call.argument<Number>("maxLines")?.toInt() ?: 1).coerceAtLeast(1)
                        val actionType = call.argument<String>("actionType") ?: "done"
                        runOnUiThread {
                            showTvInputDialog(
                                label = label,
                                initialText = initialText,
                                hint = hint,
                                maxLines = maxLines,
                                actionType = actionType,
                                result = result,
                            )
                        }
                    }
                    "closeTextInput" -> {
                        runOnUiThread {
                            dismissActiveDialog()
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        dismissActiveDialog()
        super.onDestroy()
    }

    private fun isTelevisionOrNoTouch(): Boolean {
        val uiModeManager = getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager
        if (uiModeManager?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION) {
            return true
        }
        val pm = packageManager
        if (pm.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
            pm.hasSystemFeature("android.hardware.type.television")
        ) {
            return true
        }
        return !pm.hasSystemFeature(PackageManager.FEATURE_TOUCHSCREEN)
    }

    private fun dp(value: Int): Int {
        return TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_DIP,
            value.toFloat(),
            resources.displayMetrics,
        ).toInt()
    }

    private fun dismissActiveDialog() {
        val sent = pendingSent
        val res = pendingResult
        if (sent != null && res != null && sent.compareAndSet(false, true)) {
            res.success(mapOf("confirmed" to false))
        }
        pendingSent = null
        pendingResult = null
        activeDialog?.let { dlg ->
            if (dlg.isShowing) {
                dlg.dismiss()
            }
        }
        activeDialog = null
    }

    private fun showTvInputDialog(
        label: String,
        initialText: String,
        hint: String,
        maxLines: Int,
        actionType: String,
        result: MethodChannel.Result,
    ) {
        if (isFinishing || isDestroyed) {
            result.success(mapOf("confirmed" to false))
            return
        }

        dismissActiveDialog()

        val sent = AtomicBoolean(false)
        pendingSent = sent
        pendingResult = result

        val imm = getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager
        val dialog = Dialog(this)
        dialog.requestWindowFeature(Window.FEATURE_NO_TITLE)
        dialog.setCancelable(true)
        dialog.setCanceledOnTouchOutside(true)

        val bgEmerald = Color.parseColor("#041912")
        val cardEmerald = Color.parseColor("#0A3326")
        val goldPrimary = Color.parseColor("#D4AF37")
        val goldFocus = Color.parseColor("#F2C94C")
        val borderSoft = Color.parseColor("#1B6E4E")

        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutDirection = View.LAYOUT_DIRECTION_RTL
            setPadding(dp(24), dp(20), dp(24), dp(20))
            background = GradientDrawable().apply {
                setColor(bgEmerald)
                cornerRadius = dp(18).toFloat()
                setStroke(dp(2), goldPrimary)
            }
        }

        val titleView = TextView(this).apply {
            text = if (label.isNotEmpty()) label else "إدخال النص"
            setTextColor(goldPrimary)
            textSize = 20f
            setTypeface(null, Typeface.BOLD)
            textDirection = View.TEXT_DIRECTION_RTL
            gravity = Gravity.START
            setPadding(0, 0, 0, dp(12))
        }
        container.addView(titleView)

        val editTextId = View.generateViewId()
        val confirmBtnId = View.generateViewId()
        val clearBtnId = View.generateViewId()
        val cancelBtnId = View.generateViewId()

        val editBg = StateListDrawable().apply {
            addState(
                intArrayOf(android.R.attr.state_focused),
                GradientDrawable().apply {
                    setColor(cardEmerald)
                    cornerRadius = dp(12).toFloat()
                    setStroke(dp(2), goldFocus)
                },
            )
            addState(
                intArrayOf(),
                GradientDrawable().apply {
                    setColor(cardEmerald)
                    cornerRadius = dp(12).toFloat()
                    setStroke(dp(1), borderSoft)
                },
            )
        }

        val editText = EditText(this).apply {
            id = editTextId
            setText(initialText)
            setSelection(initialText.length)
            setHint(hint)
            setTextColor(Color.WHITE)
            setHintTextColor(Color.parseColor("#A5B8B0"))
            textSize = 20f
            background = editBg
            setPadding(dp(16), dp(14), dp(16), dp(14))
            isFocusable = true
            isFocusableInTouchMode = true
            textDirection = View.TEXT_DIRECTION_FIRST_STRONG
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            )

            if (maxLines == 1) {
                isSingleLine = true
                this.maxLines = 1
                gravity = Gravity.CENTER_VERTICAL or Gravity.START
                inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
                val action = when (actionType) {
                    "search" -> EditorInfo.IME_ACTION_SEARCH
                    else -> EditorInfo.IME_ACTION_DONE
                }
                imeOptions = action or
                    EditorInfo.IME_FLAG_NO_EXTRACT_UI or
                    EditorInfo.IME_FLAG_NO_FULLSCREEN
            } else {
                isSingleLine = false
                setLines(minOf(maxLines, 5))
                this.maxLines = maxLines
                isVerticalScrollBarEnabled = true
                gravity = Gravity.TOP or Gravity.START
                inputType = InputType.TYPE_CLASS_TEXT or
                    InputType.TYPE_TEXT_FLAG_MULTI_LINE or
                    InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
                imeOptions = EditorInfo.IME_ACTION_NONE or
                    EditorInfo.IME_FLAG_NO_EXTRACT_UI or
                    EditorInfo.IME_FLAG_NO_FULLSCREEN
            }

            nextFocusDownId = confirmBtnId
        }
        container.addView(editText)

        val hintStrip = TextView(this).apply {
            text = "استخدم لوحة المفاتيح على الشاشة ثم اضغط تأكيد أو تم"
            setTextColor(Color.parseColor("#B8C9C2"))
            textSize = 13f
            textDirection = View.TEXT_DIRECTION_RTL
            gravity = Gravity.START
            setPadding(dp(4), dp(8), dp(4), dp(14))
        }
        container.addView(hintStrip)

        fun confirmAndDismiss() {
            val typed = editText.text.toString()
            imm.hideSoftInputFromWindow(editText.windowToken, 0)
            if (sent.compareAndSet(false, true)) {
                pendingSent = null
                pendingResult = null
                result.success(mapOf("confirmed" to true, "text" to typed))
            }
            if (dialog.isShowing) {
                dialog.dismiss()
            }
        }

        fun cancelAndDismiss() {
            imm.hideSoftInputFromWindow(editText.windowToken, 0)
            if (sent.compareAndSet(false, true)) {
                pendingSent = null
                pendingResult = null
                result.success(mapOf("confirmed" to false))
            }
            if (dialog.isShowing) {
                dialog.dismiss()
            }
        }

        fun buildActionButton(
            btnId: Int,
            textLabel: String,
            isPrimary: Boolean,
            onClick: () -> Unit,
        ): Button {
            val bg = StateListDrawable().apply {
                addState(
                    intArrayOf(android.R.attr.state_focused),
                    GradientDrawable().apply {
                        setColor(if (isPrimary) goldFocus else Color.parseColor("#12523B"))
                        cornerRadius = dp(10).toFloat()
                        setStroke(dp(3), Color.WHITE)
                    },
                )
                addState(
                    intArrayOf(),
                    GradientDrawable().apply {
                        setColor(if (isPrimary) goldPrimary else cardEmerald)
                        cornerRadius = dp(10).toFloat()
                        setStroke(dp(1), if (isPrimary) goldPrimary else goldFocus)
                    },
                )
            }
            return Button(this).apply {
                id = btnId
                text = textLabel
                textSize = 16f
                isAllCaps = false
                setTypeface(null, Typeface.BOLD)
                setTextColor(if (isPrimary) bgEmerald else Color.WHITE)
                background = bg
                isFocusable = true
                isFocusableInTouchMode = false
                nextFocusUpId = editTextId
                setPadding(dp(20), dp(10), dp(20), dp(10))
                setOnClickListener { onClick() }
            }
        }

        val confirmBtn = buildActionButton(confirmBtnId, "تأكيد ✓", true) { confirmAndDismiss() }
        val clearBtn = buildActionButton(clearBtnId, "مسح الكل", false) {
            editText.setText("")
            editText.requestFocus()
            imm.showSoftInput(editText, InputMethodManager.SHOW_IMPLICIT)
        }
        val cancelBtn = buildActionButton(cancelBtnId, "إلغاء", false) { cancelAndDismiss() }

        // Explicit RTL-friendly horizontal focus chaining across action buttons
        confirmBtn.nextFocusRightId = confirmBtnId
        confirmBtn.nextFocusLeftId = clearBtnId
        clearBtn.nextFocusRightId = confirmBtnId
        clearBtn.nextFocusLeftId = cancelBtnId
        cancelBtn.nextFocusRightId = clearBtnId
        cancelBtn.nextFocusLeftId = cancelBtnId

        val actionsRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.START
            layoutDirection = View.LAYOUT_DIRECTION_RTL
            addView(
                confirmBtn,
                LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                ).apply { marginEnd = dp(10) },
            )
            addView(
                clearBtn,
                LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                ).apply { marginEnd = dp(10) },
            )
            addView(
                cancelBtn,
                LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                ),
            )
        }
        container.addView(actionsRow)

        // Pressing OK on EditText (when Gboard was dismissed by Back) re-opens Gboard.
        editText.setOnClickListener {
            editText.requestFocus()
            imm.showSoftInput(editText, InputMethodManager.SHOW_IMPLICIT)
        }

        editText.setOnEditorActionListener { _, actionId, event ->
            val isActionConfirm = actionId == EditorInfo.IME_ACTION_DONE ||
                actionId == EditorInfo.IME_ACTION_SEARCH ||
                actionId == EditorInfo.IME_ACTION_GO ||
                actionId == EditorInfo.IME_ACTION_NEXT
            val isHardwareEnter = actionId == EditorInfo.IME_NULL &&
                event?.action == KeyEvent.ACTION_DOWN &&
                (event.keyCode == KeyEvent.KEYCODE_ENTER ||
                    event.keyCode == KeyEvent.KEYCODE_NUMPAD_ENTER)
            if (maxLines == 1 && (isActionConfirm || isHardwareEnter)) {
                confirmAndDismiss()
                true
            } else {
                false
            }
        }

        dialog.setContentView(container)
        dialog.window?.apply {
            setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
            setSoftInputMode(
                WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_VISIBLE or
                    WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE,
            )
            val displayWidth = resources.displayMetrics.widthPixels
            val targetWidth = minOf((displayWidth * 0.78).toInt(), dp(760))
            setLayout(targetWidth, ViewGroup.LayoutParams.WRAP_CONTENT)
            setGravity(Gravity.TOP or Gravity.CENTER_HORIZONTAL)
            attributes = attributes.apply {
                y = dp(36)
            }
        }

        dialog.setOnShowListener {
            editText.post {
                editText.requestFocus()
                editText.setSelection(editText.text?.length ?: 0)
                imm.showSoftInput(editText, InputMethodManager.SHOW_IMPLICIT)
            }
        }

        dialog.setOnDismissListener {
            imm.hideSoftInputFromWindow(editText.windowToken, 0)
            if (sent.compareAndSet(false, true)) {
                pendingSent = null
                pendingResult = null
                result.success(mapOf("confirmed" to false))
            }
            if (activeDialog === dialog) {
                activeDialog = null
            }
            window?.decorView?.post {
                window?.decorView?.requestFocus()
            }
        }

        activeDialog = dialog
        dialog.show()
    }
}

