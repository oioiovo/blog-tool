using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Text;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;

// One local page, one outstanding request. Data is never interpolated into scripts.
sealed class PreviewWindow : Form {
    protected override bool ShowWithoutActivation { get { return true; } }
}

static class Renderer {
    const string Page = "https://preview.invalid/mermaid/windows.html";
    static readonly JavaScriptSerializer Json = new JavaScriptSerializer { MaxJsonLength = 33554432 };
    static readonly StreamWriter Output = new StreamWriter(Console.OpenStandardOutput(), new UTF8Encoding(false)) { AutoFlush = true, NewLine = "\n" };
    static CoreWebView2Controller controller;
    static TaskCompletionSource<string> pending;

    static void Log(string stage) {
        if (Environment.GetEnvironmentVariable("BLOG_PREVIEW_DIAGNOSTICS") == "1")
            Console.Error.WriteLine("WebView2: " + stage);
    }

    [STAThread]
    static void Main() {
        using (var host = new PreviewWindow { ShowInTaskbar = false, Opacity = 0.01, FormBorderStyle = FormBorderStyle.None }) {
            host.Shown += async (sender, args) => {
                try {
                    await Run(host);
                } catch (WebView2RuntimeNotFoundException) {
                    Output.WriteLine(Json.Serialize(new { error = "未安装 Microsoft Edge WebView2 运行时，请重新运行安装程序。" }));
                } catch (Exception ex) {
                    Output.WriteLine(Json.Serialize(new { error = ex.Message }));
                } finally {
                    if (controller != null) controller.Close();
                    host.Close();
                }
            };
            Application.Run(host);
        }
    }

    static async Task Run(Form host) {
        var assets = Path.GetFullPath(Path.Combine(AppDomain.CurrentDomain.BaseDirectory,
            @"..\data\flutter_assets\assets"));
        var profile = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "BlogAdmin", "WebView2");
        Log("creating environment");
        var env = await CoreWebView2Environment.CreateAsync(null, profile, null);
        Log("creating controller");
        controller = await env.CreateCoreWebView2ControllerAsync(host.Handle);
        controller.Bounds = new Rectangle(0, 0, 1600, 1000);
        controller.IsVisible = true;
        var web = controller.CoreWebView2;
        web.Settings.AreDefaultScriptDialogsEnabled = false;
        web.Settings.AreHostObjectsAllowed = false;
        web.SetVirtualHostNameToFolderMapping("preview.invalid", assets, CoreWebView2HostResourceAccessKind.Deny);
        web.NavigationStarting += (s, e) => { if (e.Uri != Page) e.Cancel = true; };
        web.NewWindowRequested += (s, e) => e.Handled = true;
        web.PermissionRequested += (s, e) => e.State = CoreWebView2PermissionState.Deny;
        var ready = new TaskCompletionSource<bool>();
        web.NavigationCompleted += (s, e) => ready.TrySetResult(e.IsSuccess);
        web.WebMessageReceived += (s, e) => {
            Log("message from " + e.Source);
            if (pending == null || e.Source != Page) return;
            var message = e.TryGetWebMessageAsString();
            if (message.StartsWith("stage:")) Log(message);
            else pending.TrySetResult(message);
        };
        Log("navigating");
        web.ProcessFailed += (s, e) => {
            Log("process failed: " + e.ProcessFailedKind);
            if (e.ProcessFailedKind == CoreWebView2ProcessFailedKind.RenderProcessExited ||
                e.ProcessFailedKind == CoreWebView2ProcessFailedKind.BrowserProcessExited) {
                ready.TrySetResult(false);
                if (pending != null) pending.TrySetException(new IOException("WebView2 渲染进程已退出"));
                else host.Close();
            }
        };
        web.Navigate(Page);
        if (!await ready.Task) throw new IOException("无法加载本地预览页面");
        Log("loaded");
        var init = await web.ExecuteScriptAsync("typeof window.drawChart + ':' + typeof window.mermaid + ':' + typeof window.blogPreviewReady");
        Log(init);
        if (!init.Contains("function:object:boolean")) throw new IOException("预览脚本未加载 " + init);
        using (var reader = new StreamReader(Console.OpenStandardInput(), Encoding.UTF8)) {
            while (true) {
                Log("waiting for input");
                string request = await Task.Run(() => reader.ReadLine());
                if (request == null) return;
                pending = new TaskCompletionSource<string>(TaskCreationOptions.RunContinuationsAsynchronously);
                Log("sending request");
                web.PostWebMessageAsJson(request);
                var reply = await pending.Task;
                Log("received dimensions");
                pending = null;
                var size = Json.Deserialize<Dictionary<string, object>>(reply);
                if (size.ContainsKey("error")) {
                    Output.WriteLine(reply);
                    continue;
                }
                int width = Convert.ToInt32(size["width"]), height = Convert.ToInt32(size["height"]);
                if (width < 1 || width > 1601 || height < 1 || height > 3001)
                    throw new InvalidDataException("无效的图表尺寸");
                double scale = Math.Min(2.0, Math.Min(2600.0 / width, 4200.0 / height));
                var options = new { format = "png", captureBeyondViewport = true,
                    clip = new { x = 0, y = 0, width, height, scale } };
                string result = await web.CallDevToolsProtocolMethodAsync("Page.captureScreenshot", Json.Serialize(options));
                Log("snapshot ready");
                Output.WriteLine(result);
                Log("reply written");
            }
        }
    }
}
