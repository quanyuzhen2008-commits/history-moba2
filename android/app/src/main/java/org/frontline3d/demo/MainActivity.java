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
import androidx.webkit.WebViewAssetLoader;

public class MainActivity extends Activity {
    private WebView web;
    private WebViewAssetLoader assetLoader;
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
            if (status != null) status.setText("FRONTLINE 3D\n\n" + value +
                "\n\n资源请求数：" + intercepted.get() +
                "\n\n本地入口由 APK AssetManager 直接读取；其余资源由本地资源代理提供。");
        });
    }

    private void showDiagnostic(String value) {
        setStage(value);
        runOnUiThread(() -> { if (diagnostic != null) diagnostic.setVisibility(View.VISIBLE); });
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

        assetLoader = new WebViewAssetLoader.Builder()
            .addPathHandler("/assets/", new WebViewAssetLoader.AssetsPathHandler(this))
            .build();

        web.setWebViewClient(new WebViewClient() {
            private WebResourceResponse intercept(Uri uri) {
                WebResourceResponse response = assetLoader.shouldInterceptRequest(uri);
                if (response != null) {
                    int count = intercepted.incrementAndGet();
                    Log.i("FRONTLINE_WEB", "ASSET OK #" + count + " " + uri);
                    if (count == 1) setStage("本地 HTML 已读取，正在加载游戏脚本…");
                } else {
                    Log.e("FRONTLINE_WEB", "ASSET MISS " + uri);
                }
                return response;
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
                    if (result != null && result.contains("\"module\":true")) {
                        diagnostic.setVisibility(View.GONE);
                    } else {
                        showDiagnostic("网页已载入，但游戏脚本没有完成启动。\n检查结果：" + result);
                    }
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
                Log.e("FRONTLINE_WEB",message.message()+" @"+message.sourceId()+":"+message.lineNumber());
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