package app.guga.schedule

import android.content.Context
import android.webkit.*
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

class HtmlPreviewFactory : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?) = object : PlatformView {
        private val web = WebView(context).apply {
            settings.apply {
                allowFileAccess = false
                allowContentAccess = false
                blockNetworkLoads = true
                domStorageEnabled = false
                setGeolocationEnabled(false)
                javaScriptEnabled = true
            }
            webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) = true
                override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest) =
                    WebResourceResponse("text/plain", "utf-8", java.io.ByteArrayInputStream(byteArrayOf()))
            }
            setDownloadListener { _, _, _, _, _ -> }
            loadDataWithBaseURL(null, args as String, "text/html", "UTF-8", null)
        }
        override fun getView() = web
        override fun dispose() {
            web.stopLoading()
            web.destroy()
        }
    }
}
