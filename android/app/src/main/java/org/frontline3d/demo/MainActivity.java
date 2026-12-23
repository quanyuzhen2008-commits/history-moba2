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
import androidx.webkit.WebViewAssetLoader;

public class MainActivity extends Activity {
    private WebView web;
    private LinearLayout diagnostic;
    private TextView status;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final WebViewAssetLoader assetLoader = new WebViewAssetLoader.Builder()
        .addPathHandler("/assets/", new WebViewAssetLoader.AssetsPathHandler(this))
        .build();
    private volatile String stage = "正在创建 WebView…";
    private volatile boolean pageFinished = false;
    private volatile boolean pageCommitted = false;
    private volatile boolean playableProbeStarted = false;
    private static final String BASE_URL = "https://appassets.androidplatform.net/assets/";

    private void setStage(String value) {
        stage = value;
        Log.i("FRONTLINE_WEB", value);
        runOnUiThread(() -> {
            if (status != null) status.setText("普通战场\n\n" + value +
                "\n\n本地资源通过 AndroidX WebViewAssetLoader 加载。");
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
            if (result != null && result.contains("\"playable\":true")) {
                if (diagnostic != null) diagnostic.setVisibility(View.GONE);
            } else if (attempts > 0) {
                if (diagnostic != null) diagnostic.setVisibility(View.GONE);
                handler.postDelayed(() -> waitForPlayable(view, attempts - 1), 250);
            } else {
                showDiagnostic("核心战场未能完成首帧。\\n请把这段诊断截图发我：\\n" + result);
            }
        });
    }

    // Use the official AndroidX asset origin for the entry page and every local JS/model/texture.
    // This avoids loadDataWithBaseURL edge cases with ES module bundles and relative asset URLs.
    private void loadLocalEntry() {
        pageFinished = false;
        pageCommitted = false;
        playableProbeStarted = false;
        showDiagnostic("正在通过 AndroidX 本地资源通道启动…");
        web.loadUrl(BASE_URL + "index.html");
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
            @Override public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
                return assetLoader.shouldInterceptRequest(request.getUrl());
            }
            @Override public void onPageStarted(WebView view, String url, android.graphics.Bitmap favicon) {
                super.onPageStarted(view,url,favicon);
                showDiagnostic("本地战场入口已打开，正在启动游戏脚本…");
            }
            @Override public void onPageCommitVisible(WebView view, String url) {
                super.onPageCommitVisible(view,url);
                pageCommitted = true;
                setStage("HTML 已提交显示，正在检测游戏脚本和首帧…");
                if (!playableProbeStarted) {
                    playableProbeStarted = true;
                    waitForPlayable(view, 160);
                }
            }
            @Override public void onPageFinished(WebView view, String url) {
                super.onPageFinished(view,url);
                pageFinished = true;
                view.evaluateJavascript("(function(){return {title:document.title,ready:document.readyState,bundle:Array.from(document.scripts).some(s=>s.src.includes('frontline3d.bundle.js')),module:!!window.__frontlineModuleStarted,canvas:!!document.querySelector('canvas'),bundleError:!!window.__frontlineBundleLoadFailed,error:window.__frontlineLastError||'',url:location.href};})()", result -> {
                    Log.i("FRONTLINE_WEB","PAGE PROBE "+result);
                    if (!playableProbeStarted) {
                        playableProbeStarted = true;
                        waitForPlayable(view, 160);
                    }
                });
            }
            @Override public void onReceivedError(WebView view, WebResourceRequest request, WebResourceError error) {
                super.onReceivedError(view,request,error);
                if (request.isForMainFrame()) showDiagnostic("本地入口读取失败：" + error.getDescription());
            }
            @Override public void onReceivedHttpError(WebView view, WebResourceRequest request, WebResourceResponse response) {
                super.onReceivedHttpError(view,request,response);
                if (request.isForMainFrame()) showDiagnostic("本地入口 HTTP 错误：" + response.getStatusCode());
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

        setStage("WebView 已创建，正在连接 APK 本地资源入口…");
        loadLocalEntry();
        handler.postDelayed(() -> {
            if (!pageCommitted) showDiagnostic("启动超时：WebView 没有提交本地 HTML 页面。\n当前阶段：" + stage +
                "\n请截图反馈本版显示的具体阶段。");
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