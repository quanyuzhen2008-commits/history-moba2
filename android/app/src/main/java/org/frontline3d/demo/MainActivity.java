package org.frontline3d.demo;

import android.app.Activity;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.graphics.Color;
import android.graphics.Typeface;
import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.TextView;
import android.webkit.ConsoleMessage;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.util.Log;
import androidx.webkit.WebViewAssetLoader;

public class MainActivity extends Activity {
    private static final String TAG = "FRONTLINE_BOOT";
    private static final String BASE_URL = "https://appassets.androidplatform.net/assets/";
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final WebViewAssetLoader assetLoader = new WebViewAssetLoader.Builder()
        .addPathHandler("/assets/", new WebViewAssetLoader.AssetsPathHandler(this)).build();

    private WebView web;
    private LinearLayout diagnostic;
    private TextView status;
    private TextView elapsedView;
    private long bootStartedAt;
    private long totalStartedAt;
    private long bootGeneration;
    private boolean pageStarted;
    private boolean pageCommitted;
    private boolean playable;
    private boolean probeBusy;
    private boolean probeTimedOut;
    private boolean fallbackAttempted;
    private boolean appAssetsFallbackAttempted;
    private long probeStartedAt;
    private String stage = "正在创建 Android WebView…";
    private String lastJsState = "网页脚本尚未回报";
    private final Runnable bootTicker = new Runnable() {
        @Override public void run() {
            if (!playable) renderStatus();
            handler.postDelayed(this, 500);
        }
    };

    private void updateStatus(String detail) {
        stage = detail;
        Log.i(TAG, detail);
        runOnUiThread(() -> renderStatus());
    }

    private void renderStatus() {
        if (status == null) return;
        long seconds = Math.max(0, (SystemClock.elapsedRealtime() - bootStartedAt) / 1000);
        status.setText("普通战场 · 启动诊断\n\n" + stage +
            "\n\n网页状态：" + lastJsState +
            "\n\n本轮耗时：" + seconds + " 秒" +
            "\n累计耗时：" + Math.max(0, (SystemClock.elapsedRealtime() - totalStartedAt) / 1000) + " 秒" +
            "\n\n诊断层由 Android 原生界面显示；不会因网页脚本卡住而停止计时。");
        if (elapsedView != null) elapsedView.setText("本轮 " + seconds + " 秒 · 累计 " + Math.max(0, (SystemClock.elapsedRealtime() - totalStartedAt) / 1000) + " 秒");
    }

    private void showDiagnostic(String detail) {
        updateStatus(detail);
        runOnUiThread(() -> { if (diagnostic != null) diagnostic.setVisibility(View.VISIBLE); });
    }

    private void scheduleProbe() {
        handler.postDelayed(this::probePage, 500);
    }

    private void probePage() {
        if (web == null || playable || !pageStarted || probeBusy || probeTimedOut) return;
        probeBusy = true;
        final long generation = bootGeneration;
        probeStartedAt = SystemClock.elapsedRealtime();
        final long thisProbe = probeStartedAt;
        handler.postDelayed(() -> {
            if (generation == bootGeneration && probeBusy && probeStartedAt == thisProbe && !playable) {
                probeBusy = false;
                probeTimedOut = true;
                lastJsState = "网页 JavaScript 诊断请求超过 4 秒没有回调";
                showDiagnostic("网页主线程诊断超时：Android 原生计时仍在运行。为避免堆积诊断请求，已暂停自动探测；请使用下方按钮重新启动本轮。\n本轮编号：" + generation);
            }
        }, 4000);
        final String js = "(function(){var c=document.querySelector('canvas');" +
            "return JSON.stringify({ready:document.readyState,title:document.title,module:!!window.__frontlineModuleStarted," +
            "playable:!!window.__frontlinePlayableShown,bootStage:window.__frontlineBootStage||'not-reported',error:window.__frontlineLastError||'',bundleFailed:!!window.__frontlineBundleLoadFailed," +
            "canvas:!!c,canvasCount:document.querySelectorAll('canvas').length,scriptCount:document.scripts.length})})()";
        try {
            web.evaluateJavascript(js, result -> {
                if (generation != bootGeneration || thisProbe != probeStartedAt || probeTimedOut) return;
                probeBusy = false;
                if (result == null) {
                    lastJsState = "WebView 未返回 JavaScript 诊断结果（null）";
                    updateStatus("网页诊断调用没有返回结果；正在区分页面阻塞与脚本未加载。");
                } else {
                    lastJsState = result;
                    Log.i(TAG, "PAGE_PROBE " + result);
                    try {
                        Object decoded = new org.json.JSONTokener(result).nextValue();
                        String payload = decoded instanceof String ? (String) decoded : result;
                        org.json.JSONObject data = new org.json.JSONObject(payload);
                        if (data.optBoolean("playable", false)) {
                            playable = true;
                            updateStatus("游戏已完成首帧渲染，进入战场。");
                            if (diagnostic != null) diagnostic.setVisibility(View.GONE);
                            return;
                        }
                        String pageError = data.optString("error", "");
                        if (!pageError.isEmpty()) {
                            showDiagnostic("网页报告启动错误：" + pageError);
                        } else if (data.optBoolean("bundleFailed", false)) {
                            showDiagnostic("本地游戏主脚本加载失败。请截图反馈完整诊断。");
                        } else if (data.optBoolean("module", false)) {
                            updateStatus("游戏脚本已执行；内部阶段：" + data.optString("bootStage", "未知") + "；正在创建图形引擎并绘制第一帧…");
                        } else if (pageCommitted) {
                            updateStatus("HTML 已加载，主游戏脚本尚未执行；正在检查本地脚本加载…");
                        }
                    } catch (Exception parseError) {
                        lastJsState = "诊断数据解析失败：" + parseError.getMessage();
                    }
                }
                if (!playable) scheduleProbe();
            });
        } catch (Throwable t) {
            probeBusy = false;
            showDiagnostic("读取网页启动状态失败：" + t.getClass().getSimpleName() + ": " + t.getMessage());
            scheduleProbe();
        }
    }

    private void loadLocalEntry() {
        bootGeneration++;
        final long generation = bootGeneration;
        if (totalStartedAt == 0) totalStartedAt = SystemClock.elapsedRealtime();
        bootStartedAt = SystemClock.elapsedRealtime();
        pageStarted = false;
        pageCommitted = false;
        playable = false;
        probeBusy = false;
        probeTimedOut = false;
        fallbackAttempted = false;
        appAssetsFallbackAttempted = false;
        lastJsState = "等待本地 HTML";
        showDiagnostic("正在检查 APK 本地入口并启动快速通道…");
        try {
            long htmlBytes;
            long bundleBytes;
            try (java.io.InputStream in = getAssets().open("index.html")) { htmlBytes = in.available(); }
            try (java.io.InputStream in = getAssets().open("frontline3d.bundle.js")) { bundleBytes = in.available(); }
            if (htmlBytes <= 0 || bundleBytes <= 0) {
                showDiagnostic("APK 本地资源不完整：index.html=" + htmlBytes + "，主脚本=" + bundleBytes + " 字节");
                return;
            }
            Log.i(TAG, "BOOT_PREFLIGHT htmlBytes=" + htmlBytes + " bundleBytes=" + bundleBytes);
            lastJsState = "APK 本地资源预检通过";
        } catch (Exception assetError) {
            showDiagnostic("APK 本地资源预检失败：" + assetError.getClass().getSimpleName() + ": " + assetError.getMessage());
            return;
        }
        web.loadUrl("file:///android_asset/index.html");
        // Retry through AndroidX WebViewAssetLoader only if the direct APK route stalls.
        handler.postDelayed(() -> {
            if (generation != bootGeneration || playable || web == null || pageStarted || appAssetsFallbackAttempted) return;
            appAssetsFallbackAttempted = true;
            showDiagnostic("快速本地通道 2 秒内未启动，切换 AndroidX 本地资源通道…");
            Log.w(TAG, "FALLBACK_TO_APPASSETS url=" + web.getUrl() + " progress=" + web.getProgress());
            web.stopLoading();
            web.loadUrl(BASE_URL + "index.html");
        }, 2000);
        handler.postDelayed(() -> {
            if (generation == bootGeneration && !playable && web != null) {
                showDiagnostic("启动超过 15 秒仍未进入战场。APK 直读通道：" + (pageStarted ? "已启动" : "未启动") +
                    "；备用通道：" + (appAssetsFallbackAttempted ? "已尝试" : "未触发") +
                    "；当前 URL：" + web.getUrl() + "；WebView 进度：" + web.getProgress() +
                    "\n请截图反馈，保留当前诊断信息。");
            }
        }, 15000);
    }

    @Override public void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        getWindow().getDecorView().setSystemUiVisibility(
            View.SYSTEM_UI_FLAG_FULLSCREEN | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION |
            View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_LAYOUT_STABLE |
            View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION);
        getWindow().setStatusBarColor(Color.BLACK);

        FrameLayout root = new FrameLayout(this);
        root.setBackgroundColor(Color.rgb(17, 23, 21));
        web = new WebView(this);
        web.setBackgroundColor(Color.rgb(17, 23, 21));
        root.addView(web, new FrameLayout.LayoutParams(-1, -1));

        diagnostic = new LinearLayout(this);
        diagnostic.setOrientation(LinearLayout.VERTICAL);
        diagnostic.setGravity(Gravity.CENTER);
        diagnostic.setPadding(34, 28, 34, 28);
        diagnostic.setBackgroundColor(Color.rgb(17, 23, 21));
        ProgressBar spinner = new ProgressBar(this);
        diagnostic.addView(spinner, new LinearLayout.LayoutParams(-2, -2));
        status = new TextView(this);
        status.setTextColor(Color.rgb(235, 229, 207));
        status.setTextSize(15);
        status.setGravity(Gravity.CENTER);
        status.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
        LinearLayout.LayoutParams sp = new LinearLayout.LayoutParams(-1, -2);
        sp.topMargin = 24;
        diagnostic.addView(status, sp);
        elapsedView = new TextView(this);
        elapsedView.setTextColor(Color.rgb(218, 197, 139));
        elapsedView.setTextSize(13);
        elapsedView.setGravity(Gravity.CENTER);
        LinearLayout.LayoutParams ep = new LinearLayout.LayoutParams(-1, -2);
        ep.topMargin = 14;
        diagnostic.addView(elapsedView, ep);
        TextView retry = new TextView(this);
        retry.setText("重新启动游戏");
        retry.setTextColor(Color.WHITE);
        retry.setTextSize(15);
        retry.setGravity(Gravity.CENTER);
        retry.setPadding(28, 20, 28, 20);
        retry.setBackgroundColor(Color.rgb(92, 83, 54));
        LinearLayout.LayoutParams rp = new LinearLayout.LayoutParams(-2, -2);
        rp.topMargin = 26;
        diagnostic.addView(retry, rp);
        retry.setOnClickListener(v -> {
            if (web != null) {
                web.stopLoading();
                web.loadUrl("about:blank");
            }
            handler.postDelayed(() -> {
                if (web != null) loadLocalEntry();
            }, 150);
        });
        root.addView(diagnostic, new FrameLayout.LayoutParams(-1, -1));
        setContentView(root);

        web.setWebViewClient(new WebViewClient() {
            @Override public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
                WebResourceResponse response = assetLoader.shouldInterceptRequest(request.getUrl());
                Log.i(TAG, "ASSET_REQUEST " + request.getUrl() + " handled=" + (response != null));
                return response;
            }
            @Override public void onPageStarted(WebView view, String url, android.graphics.Bitmap favicon) {
                super.onPageStarted(view, url, favicon);
                pageStarted = true;
                showDiagnostic("本地页面请求已开始，正在读取 APK 内置 HTML…");
            }
            @Override public void onPageCommitVisible(WebView view, String url) {
                super.onPageCommitVisible(view, url);
                pageCommitted = true;
                updateStatus("HTML 已提交给 WebView，正在检查游戏脚本、WebGL 和首帧…");
                scheduleProbe();
            }
            @Override public void onPageFinished(WebView view, String url) {
                super.onPageFinished(view, url);
                pageCommitted = true;
                updateStatus("HTML 读取完成，正在等待游戏引擎初始化和第一帧…");
                scheduleProbe();
            }
            @Override public void onReceivedError(WebView view, WebResourceRequest request, WebResourceError error) {
                super.onReceivedError(view, request, error);
                String message = "WebView 资源读取错误：" + error.getDescription();
                Log.e(TAG, message + " url=" + request.getUrl() + " mainFrame=" + request.isForMainFrame());
                if (request.isForMainFrame() || request.getUrl().toString().endsWith("frontline3d.bundle.js") || request.getUrl().toString().endsWith("index.html")) showDiagnostic(message + "\n" + request.getUrl());
            }
            @Override public void onReceivedHttpError(WebView view, WebResourceRequest request, WebResourceResponse response) {
                super.onReceivedHttpError(view, request, response);
                String message = "本地资源 HTTP 状态异常：" + response.getStatusCode() + " " + request.getUrl();
                Log.e(TAG, message);
                if (request.isForMainFrame()) showDiagnostic(message);
            }
        });
        web.setWebChromeClient(new WebChromeClient() {
            @Override public boolean onConsoleMessage(ConsoleMessage message) {
                String line = message.message() + " @" + message.sourceId() + ":" + message.lineNumber();
                Log.println(message.messageLevel() == ConsoleMessage.MessageLevel.ERROR ? Log.ERROR : Log.INFO, TAG, line);
                if (message.messageLevel() == ConsoleMessage.MessageLevel.ERROR) showDiagnostic("JavaScript 控制台错误：\n" + line);
                return true;
            }
            @Override public void onProgressChanged(WebView view, int progress) {
                if (!playable && progress > 0) Log.i(TAG, "WEBVIEW_LOAD_PROGRESS " + progress + "%");
            }
        });

        WebSettings settings = web.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setJavaScriptCanOpenWindowsAutomatically(false);
        settings.setSafeBrowsingEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setAllowFileAccess(true);
        settings.setAllowFileAccessFromFileURLs(true);
        settings.setAllowUniversalAccessFromFileURLs(false);
        settings.setAllowContentAccess(false);
        settings.setLoadsImagesAutomatically(true);
        settings.setMediaPlaybackRequiresUserGesture(true);
        settings.setSupportZoom(false);
        settings.setBuiltInZoomControls(false);
        web.setLayerType(View.LAYER_TYPE_HARDWARE, null);
        if (android.os.Build.VERSION.SDK_INT >= 26) {
            web.setRendererPriorityPolicy(WebView.RENDERER_PRIORITY_IMPORTANT, true);
        }
        if (android.os.Build.VERSION.SDK_INT >= 29) {
            web.setWebViewRenderProcessClient(new android.webkit.WebViewRenderProcessClient() {
                @Override public void onRenderProcessUnresponsive(WebView view, android.webkit.WebViewRenderProcess renderer) {
                    showDiagnostic("Android WebView 渲染进程无响应。当前网页状态：" + lastJsState + "。已保留现场，不自动重载。");
                    Log.e(TAG, "WEBVIEW_RENDERER_UNRESPONSIVE url=" + view.getUrl());
                }
                @Override public void onRenderProcessResponsive(WebView view, android.webkit.WebViewRenderProcess renderer) {
                    Log.i(TAG, "WEBVIEW_RENDERER_RESPONSIVE url=" + view.getUrl());
                }
            });
        }

        bootStartedAt = SystemClock.elapsedRealtime();
        handler.post(bootTicker);
        loadLocalEntry();
    }

    @Override public void onBackPressed() {
        if (web != null && web.canGoBack()) web.goBack(); else super.onBackPressed();
    }

    @Override protected void onDestroy() {
        handler.removeCallbacksAndMessages(null);
        if (web != null) { web.destroy(); web = null; }
        super.onDestroy();
    }
}
