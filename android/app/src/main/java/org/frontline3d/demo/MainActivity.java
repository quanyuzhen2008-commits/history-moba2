package org.frontline3d.demo;

import android.app.Activity;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.View;
import android.view.Gravity;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.graphics.Color;
import android.graphics.Typeface;
import android.webkit.WebChromeClient;
import android.webkit.ConsoleMessage;
import android.util.Log;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceError;
import android.webkit.WebResourceResponse;
import android.net.Uri;
import java.io.InputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.atomic.AtomicInteger;
import android.content.res.AssetManager;

public class MainActivity extends Activity {
    private WebView web;
    private LinearLayout diagnostic;
    private TextView status;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final AtomicInteger intercepted = new AtomicInteger(0);
    private volatile String stage = "正在创建 WebView…";
    private volatile boolean pageFinished = false;
    private static final String BASE_URL = "https://appassets.androidplatform.net/assets/";

    private void setStage(String value) {
        stage = value;
        Log.i("FRONTLINE_WEB", value);
        runOnUiThread(() -> {
            if (status != null) status.setText("普通战场\n\n" + value +
                "\n\n资源请求数：" + intercepted.get() +
                "\n\n本地入口由 APK AssetManager 直接读取；其余资源由本地资源代理提供。");
        });
    }

    private void showDiagnostic(String value) {
        setStage(value);
        runOnUiThread(() -> { if (diagnostic != null) diagnostic.setVisibility(View.VISIBLE); });
    }

    private void waitForPlayable(WebView view, int attempts) {
        if (view == null || attempts < 0) return;
        String probe = "(function(){return {module:!!window.__frontlineModuleStarted,playable:!!window.__frontlinePlayableShown,error:window.__frontlineLastError||'',canvas:!!document.querySelector('canvas')}})()";
        view.evaluateJavascript(probe, result -> {
            Log.i("FRONTLINE_WEB", "PLAYABLE PROBE " + result);
            if (result != null && result.contains("\\"playable\\":true")) {
                if (diagnostic != null) diagnostic.setVisibility(View.GONE);
            } else if (attempts > 0) {
                if (diagnostic != null) diagnostic.setVisibility(View.GONE);
                handler.postDelayed(() -> waitForPlayable(view, attempts - 1), 250);
            } else {
                showDiagnostic("游戏脚本已加载，但核心战场没有完成首帧。\\n诊断结果：" + result);
            }
        });
    }

    // Read the entry HTML directly from the APK. This avoids relying on WebView's
    // first navigation request to appassets.androidplatform.net being intercepted.
    private void loadLocalEntry() {
        pageFinished = false;
        intercepted.set(0);
        showDiagnostic("正在从 APK 内直接读取 index.html…");
        try (InputStream in = getAssets().open("index.html");
             ByteArrayOutputStream out = new ByteArrayOutputStream()) {
            byte[] buffer = new byte[16 * 1024];
            int n;
            while ((n = in.read(buffer)) != -1) out.write(buffer, 0, n);
            String html = out.toString("UTF-8");
            Log.i("FRONTLINE_WEB", "APK index.html bytes=" + out.size());
            // Feed the HTML bytes we just read directly to WebView. The previous
            // loadUrl(BASE_URL + "index.html") discarded this string and depended
            // on WebView intercepting its own first appassets navigation. That
            // first request was the reported zero-resource startup failure.
            web.loadDataWithBaseURL(BASE_URL, html, "text/html", "UTF-8", null);
        } catch (IOException e) {
            showDiagnostic("APK 内找不到或无法读取 index.html：\n" + e.getMessage());
            Log.e("FRONTLINE_WEB", "Cannot read APK index.html", e);
        }
    }

    @Override public void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        getWindow().getDecorView().setSystemUiVisibility(
            View.SYSTEM_UI_FLAG_FULLSCREEN | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION |
            View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_LAYOUT_STABLE |
            View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION);
        getWindow().setStatusBarColor(Color.BLACK);

        FrameLayout root = new FrameLayout(this);
        root.setBackgroundColor(Color.rgb(20,25,24));
        web = new WebView(this);
        web.setBackgroundColor(Color.rgb(20,25,24));
        root.addView(web, new FrameLayout.LayoutParams(-1,-1));

        diagnostic = new LinearLayout(this);
        diagnostic.setOrientation(LinearLayout.VERTICAL);
        diagnostic.setGravity(Gravity.CENTER);
        diagnostic.setPadding(32,32,32,32);
        diagnostic.setBackgroundColor(Color.rgb(20,27,25));
        status = new TextView(this);
        status.setTextColor(Color.rgb(232,228,207));
        status.setTextSize(16);
        status.setGravity(Gravity.CENTER);
        status.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
        diagnostic.addView(status, new LinearLayout.LayoutParams(-1,-2));
        TextView retry = new TextView(this);
        retry.setText("重新加载");
        retry.setTextColor(Color.WHITE);
        retry.setTextSize(16);
        retry.setGravity(Gravity.CENTER);
        retry.setPadding(28,22,28,22);
        retry.setBackgroundColor(Color.rgb(92,83,54));
        LinearLayout.LayoutParams rp = new LinearLayout.LayoutParams(-2,-2);
        rp.topMargin = 28;
        diagnostic.addView(retry,rp);
        retry.setOnClickListener(v -> { web.stopLoading(); web.clearCache(true); loadLocalEntry(); });
        root.addView(diagnostic,new FrameLayout.LayoutParams(-1,-1));
        setContentView(root);

        web.setWebViewClient(new WebViewClient() {
            private WebResourceResponse intercept(Uri uri) {
                if (!"appassets.androidplatform.net".equals(uri.getHost()) ||
                    uri.getPath() == null || !uri.getPath().startsWith("/assets/")) return null;
                String path = uri.getPath().substring("/assets/".length());
                if (path.isEmpty() || path.contains("..") || path.startsWith("/"))
                    return new WebResourceResponse("text/plain", "UTF-8", 400, "Bad Request",
                        java.util.Collections.emptyMap(),
                        new java.io.ByteArrayInputStream("bad asset path".getBytes(StandardCharsets.UTF_8)));
                try {
                    InputStream stream = getAssets().open(path, AssetManager.ACCESS_STREAMING);
                    String lower = path.toLowerCase(java.util.Locale.ROOT);
                    String mime = lower.endsWith(".html") ? "text/html" :
                        lower.endsWith(".js") || lower.endsWith(".mjs") ? "application/javascript" :
                        lower.endsWith(".css") ? "text/css" :
                        lower.endsWith(".json") ? "application/json" :
                        lower.endsWith(".jpg") || lower.endsWith(".jpeg") ? "image/jpeg" :
                        lower.endsWith(".png") ? "image/png" :
                        lower.endsWith(".webp") ? "image/webp" :
                        lower.endsWith(".glb") ? "model/gltf-binary" :
                        lower.endsWith(".wasm") ? "application/wasm" : "application/octet-stream";
                    int count = intercepted.incrementAndGet();
                    Log.i("FRONTLINE_WEB", "APK ASSET OK #" + count + " " + path);
                    if (path.equals("index.html")) setStage("APK 本地 HTML 已响应，正在启动游戏…");
                    return new WebResourceResponse(mime, null, 200, "OK",
                        java.util.Collections.singletonMap("Access-Control-Allow-Origin", "*"), stream);
                } catch (IOException e) {
                    Log.e("FRONTLINE_WEB", "APK ASSET MISS " + path, e);
                    return new WebResourceResponse("text/plain", "UTF-8", 404, "Not Found",
                        java.util.Collections.emptyMap(),
                        new java.io.ByteArrayInputStream(("asset not found: " + path).getBytes(StandardCharsets.UTF_8)));
                }
            }
            @Override public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
                return intercept(request.getUrl());
            }
            @Override public WebResourceResponse shouldInterceptRequest(WebView view, String url) {
                return intercept(Uri.parse(url));
            }
            @Override public void onPageStarted(WebView view, String url, android.graphics.Bitmap favicon) {
                super.onPageStarted(view,url,favicon);
                showDiagnostic("APK 内的 HTML 已交给 WebView…\n" + url);
            }
            @Override public void onPageCommitVisible(WebView view, String url) {
                super.onPageCommitVisible(view,url);
                setStage("HTML 已显示，正在等待游戏脚本…");
            }
            @Override public void onPageFinished(WebView view, String url) {
                super.onPageFinished(view,url);
                pageFinished = true;
                setStage("HTML 页面加载完成，检查游戏脚本…");
                view.evaluateJavascript("(function(){return {title:document.title,ready:document.readyState,bundle:Array.from(document.scripts).some(s=>s.src.includes('frontline3d.bundle.js')),module:!!window.__frontlineModuleStarted,canvas:!!document.querySelector('canvas'),url:location.href};})()", result -> {
                    Log.i("FRONTLINE_WEB","PAGE PROBE "+result);
                    waitForPlayable(view, 48);
                });
            }
            @Override public void onReceivedError(WebView view, WebResourceRequest request, WebResourceError error) {
                super.onReceivedError(view,request,error);
                if (request.isForMainFrame()) showDiagnostic("网页读取失败：" + error.getDescription());
            }
            @Override public void onReceivedHttpError(WebView view, WebResourceRequest request, WebResourceResponse response) {
                super.onReceivedHttpError(view,request,response);
                if (request.isForMainFrame()) showDiagnostic("页面 HTTP 错误：" + response.getStatusCode());
            }
        });
        web.setWebChromeClient(new WebChromeClient() {
            @Override public boolean onConsoleMessage(ConsoleMessage message) {
                Log.println(message.messageLevel() == ConsoleMessage.MessageLevel.ERROR ? Log.ERROR : Log.INFO,
                    "FRONTLINE_WEB", message.message()+" @"+message.sourceId()+":"+message.lineNumber());
                if (message.messageLevel() == ConsoleMessage.MessageLevel.ERROR)
                    showDiagnostic("游戏脚本报错：\n" + message.message());
                return true;
            }
        });
        WebSettings s=web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setJavaScriptCanOpenWindowsAutomatically(false);
        s.setSafeBrowsingEnabled(true);
        s.setDomStorageEnabled(true);
        s.setAllowFileAccess(false);
        s.setAllowContentAccess(false);
        s.setLoadsImagesAutomatically(true);
        s.setMediaPlaybackRequiresUserGesture(true);
        s.setSupportZoom(false);
        s.setBuiltInZoomControls(false);
        web.setLayerType(View.LAYER_TYPE_HARDWARE,null);

        setStage("WebView 已创建，正在从 APK 直接读取入口文件…");
        loadLocalEntry();
        handler.postDelayed(() -> {
            if (!pageFinished) showDiagnostic("启动超时：WebView 没有完成本地 HTML 加载。\n当前阶段：" + stage +
                "\n成功读取的本地子资源数：" + intercepted.get() +
                "\n若为 0，请检查 HTML/资源代理；若大于 0，请检查脚本执行错误。");
        },12000);
    }

    @Override public void onBackPressed() {
        if(web!=null && web.canGoBack()) web.goBack(); else super.onBackPressed();
    }
    @Override protected void onDestroy() {
        handler.removeCallbacksAndMessages(null);
        if(web!=null){web.destroy();web=null;}
        super.onDestroy();
    }
}