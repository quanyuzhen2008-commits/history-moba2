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
    private WebViewAssetLoader assetLoader;
    private FrameLayout root;
    private LinearLayout diagnostic;
    private TextView status;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private String stage = "正在创建 WebView…";
    private boolean pageFinished = false;
    private int intercepted = 0;

    private void setStage(String value) {
        stage = value;
        Log.i("FRONTLINE_WEB", value);
        if (status != null) status.setText("FRONTLINE 3D\n\n" + value +
            "\n\n资源请求数：" + intercepted +
            "\n\n如果长时间停在这里，说明 Android 本地网页资源没有正常加载。");
    }

    private void showDiagnostic(String value) {
        setStage(value);
        if (diagnostic != null) diagnostic.setVisibility(View.VISIBLE);
    }

    @Override public void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        getWindow().getDecorView().setSystemUiVisibility(
            View.SYSTEM_UI_FLAG_FULLSCREEN |
            View.SYSTEM_UI_FLAG_HIDE_NAVIGATION |
            View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY |
            View.SYSTEM_UI_FLAG_LAYOUT_STABLE |
            View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN |
            View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION);
        getWindow().setStatusBarColor(Color.BLACK);

        root = new FrameLayout(this);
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
        retry.setOnClickListener(v -> {
            pageFinished = false;
            intercepted = 0;
            diagnostic.setVisibility(View.VISIBLE);
            setStage("正在重新请求本地 index.html…");
            web.clearCache(true);
            web.loadUrl("https://appassets.androidplatform.net/assets/index.html");
        });
        root.addView(diagnostic,new FrameLayout.LayoutParams(-1,-1));
        setContentView(root);
        setStage("WebView 已创建，正在读取 APK 内的 index.html…");

        assetLoader = new WebViewAssetLoader.Builder()
            .addPathHandler("/assets/", new WebViewAssetLoader.AssetsPathHandler(this))
            .build();

        web.setWebViewClient(new WebViewClient() {
            @Override public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
                WebResourceResponse response = assetLoader.shouldInterceptRequest(request.getUrl());
                if (response != null) {
                    intercepted++;
                    Log.i("FRONTLINE_WEB","ASSET OK " + request.getUrl());
                } else {
                    Log.e("FRONTLINE_WEB","ASSET MISS " + request.getUrl());
                }
                return response;
            }
            @Override public WebResourceResponse shouldInterceptRequest(WebView view, String url) {
                WebResourceResponse response = assetLoader.shouldInterceptRequest(android.net.Uri.parse(url));
                if (response != null) {
                    intercepted++;
                    Log.i("FRONTLINE_WEB","ASSET OK legacy " + url);
                } else {
                    Log.e("FRONTLINE_WEB","ASSET MISS legacy " + url);
                }
                return response;
            }
            @Override public void onPageStarted(WebView view, String url, android.graphics.Bitmap favicon) {
                super.onPageStarted(view,url,favicon);
                showDiagnostic("WebView 已开始加载页面…\n" + url);
            }
            @Override public void onPageCommitVisible(WebView view, String url) {
                super.onPageCommitVisible(view,url);
                setStage("HTML 已显示，正在等待游戏脚本…");
            }
            @Override public void onPageFinished(WebView view, String url) {
                super.onPageFinished(view,url);
                pageFinished = true;
                setStage("HTML 页面加载完成，检查游戏脚本…");
                view.evaluateJavascript("(function(){return {title:document.title,ready:document.readyState,bundle:!!document.querySelector('script[src*=frontline3d\\\\.bundle]'),module:!!window.__frontlineModuleStarted,webgl:!!document.querySelector('canvas'),url:location.href};})()", result -> {
                    Log.i("FRONTLINE_WEB","PAGE PROBE "+result);
                    if (result != null && result.contains("\\"module\\":true")) {
                        diagnostic.setVisibility(View.GONE);
                    } else {
                        showDiagnostic("网页已载入，但游戏脚本没有完成启动。\n检查结果：" + result);
                    }
                });
            }
            @Override public void onReceivedError(WebView view, WebResourceRequest request, WebResourceError error) {
                super.onReceivedError(view,request,error);
                if (request.isForMainFrame()) showDiagnostic("网页读取失败： " + error.getDescription());
            }
            @Override public void onReceivedHttpError(WebView view, WebResourceRequest request, WebResourceResponse response) {
                super.onReceivedHttpError(view,request,response);
                if (request.isForMainFrame()) showDiagnostic("页面 HTTP 错误：" + response.getStatusCode());
            }
        });
        web.setWebChromeClient(new WebChromeClient() {
            @Override public boolean onConsoleMessage(ConsoleMessage message) {
                Log.e("FRONTLINE_WEB",message.message()+" @"+message.sourceId()+":"+message.lineNumber());
                runOnUiThread(() -> showDiagnostic("游戏脚本报错：\n" + message.message()));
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
        web.loadUrl("https://appassets.androidplatform.net/assets/index.html");

        handler.postDelayed(() -> {
            if (!pageFinished) showDiagnostic("启动超时：Android 没有收到网页加载完成信号。\n当前阶段：" + stage +
                "\n已成功读取的 APK 资源请求：" + intercepted +
                "\n这不是地图生成慢，而是页面或脚本加载链路没有完成。");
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