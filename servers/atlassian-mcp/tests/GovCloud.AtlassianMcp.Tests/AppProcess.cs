using System.Diagnostics;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.Logging;

namespace GovCloud.AtlassianMcp.Tests;

public sealed class RepoRoot
{
    public static string Find()
    {
        var dir = new DirectoryInfo(AppContext.BaseDirectory);
        while (dir is not null)
        {
            if (File.Exists(Path.Combine(dir.FullName, "compose.yaml")))
                return dir.FullName;
            dir = dir.Parent;
        }

        throw new InvalidOperationException("Could not find compose.yaml.");
    }

    public static string AppDll =>
        Path.Combine(Find(), "src", "GovCloud.AtlassianMcp", "bin", "Debug", "net10.0", "atlassian-mcp.dll");
}

public sealed class SiteStandIn : IAsyncDisposable
{
    private readonly WebApplication _app;
    private int _calls;
    public int Status { get; set; } = 200;
    public string BaseUrl { get; }
    public int Calls => _calls;

    private SiteStandIn(WebApplication app, string baseUrl)
    {
        _app = app;
        BaseUrl = baseUrl;
    }

    public static async Task<SiteStandIn> StartAsync()
    {
        var port = FreePort();
        var builder = WebApplication.CreateBuilder();
        builder.WebHost.PreferHostingUrls(false);
        builder.WebHost.UseUrls($"http://127.0.0.1:{port}");
        builder.Logging.ClearProviders();
        var app = builder.Build();
        var standIn = new SiteStandIn(app, $"http://127.0.0.1:{port}");
        app.MapGet("/rest/api/3/myself", () =>
        {
            Interlocked.Increment(ref standIn._calls);
            return Results.Text("{\"displayName\":\"Test\"}", "application/json", statusCode: standIn.Status);
        });
        await app.StartAsync();
        return standIn;
    }

    public static int FreePort()
    {
        var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        var port = ((IPEndPoint)listener.LocalEndpoint).Port;
        listener.Stop();
        return port;
    }

    public async ValueTask DisposeAsync()
    {
        await _app.StopAsync();
        await _app.DisposeAsync();
    }
}

public sealed class RunningApp : IAsyncDisposable
{
    private readonly Process _process;
    private readonly StringBuilder _output = new();
    public string PageUrl { get; }
    public int ExitCode => _process.HasExited ? _process.ExitCode : -1;
    public string Output => _output.ToString();

    private RunningApp(Process process, string pageUrl)
    {
        _process = process;
        PageUrl = pageUrl;
    }

    public static async Task<RunningApp> StartAsync(
        IReadOnlyDictionary<string, string?> environment,
        bool waitForPage = true)
    {
        var pageUrl = environment.TryGetValue("PAGE_BIND_URL", out var bind) && !string.IsNullOrWhiteSpace(bind)
            ? bind!
            : "http://127.0.0.1:18080";
        var start = new ProcessStartInfo("dotnet", $"exec \"{RepoRoot.AppDll}\"")
        {
            WorkingDirectory = RepoRoot.Find(),
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            UseShellExecute = false
        };
        start.Environment.Remove("ASPNETCORE_URLS");
        start.Environment.Remove("ASPNETCORE_HTTP_PORTS");
        start.Environment.Remove("ASPNETCORE_HTTPS_PORTS");
        start.Environment["ASPNETCORE_ENVIRONMENT"] = "Production";
        foreach (var pair in environment)
        {
            if (pair.Value is null)
                start.Environment.Remove(pair.Key);
            else
                start.Environment[pair.Key] = pair.Value;
        }

        var process = Process.Start(start) ?? throw new InvalidOperationException("The server process did not start.");
        var app = new RunningApp(process, pageUrl.Replace("0.0.0.0", "127.0.0.1", StringComparison.Ordinal));
        process.OutputDataReceived += (_, eventArgs) => app.Append(eventArgs.Data);
        process.ErrorDataReceived += (_, eventArgs) => app.Append(eventArgs.Data);
        process.BeginOutputReadLine();
        process.BeginErrorReadLine();

        if (!waitForPage)
            return app;

        using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(2) };
        for (var attempt = 0; attempt < 50; attempt++)
        {
            if (process.HasExited)
                throw new InvalidOperationException($"Server exited {process.ExitCode}: {app.Output}");
            try
            {
                var response = await http.GetAsync(app.PageUrl);
                if (response.IsSuccessStatusCode)
                    return app;
            }
            catch (HttpRequestException)
            {
            }
            catch (TaskCanceledException)
            {
            }

            await Task.Delay(200);
        }

        throw new TimeoutException($"The page did not open. {app.Output}");
    }

    public async Task<string> GetPageAsync()
    {
        using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(10) };
        return await http.GetStringAsync(PageUrl);
    }

    public async Task<string> PostAsync(string path)
    {
        using var http = new HttpClient(new HttpClientHandler { AllowAutoRedirect = true })
        {
            Timeout = TimeSpan.FromSeconds(30)
        };
        var response = await http.PostAsync(PageUrl.TrimEnd('/') + path, new StringContent(""));
        return await response.Content.ReadAsStringAsync();
    }

    public async Task<int> WaitForExitAsync()
    {
        using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(15));
        try
        {
            await _process.WaitForExitAsync(timeout.Token);
        }
        catch (OperationCanceledException)
        {
            throw new TimeoutException($"The process did not exit. {Output}");
        }

        return _process.ExitCode;
    }

    public async ValueTask DisposeAsync()
    {
        if (!_process.HasExited)
        {
            _process.Kill(entireProcessTree: true);
            await _process.WaitForExitAsync();
        }

        _process.Dispose();
    }

    private void Append(string? line)
    {
        if (line is null)
            return;
        lock (_output)
            _output.AppendLine(line);
    }
}

public sealed class StdioApp : IAsyncDisposable
{
    private readonly Process _process;
    private readonly StringBuilder _errors = new();
    private readonly List<string> _stdout = [];

    private StdioApp(Process process)
    {
        _process = process;
    }

    public IReadOnlyList<string> Stdout => _stdout;
    public string Errors => _errors.ToString();

    public static StdioApp Start(IReadOnlyDictionary<string, string?> environment, params string[] args)
    {
        var start = new ProcessStartInfo("dotnet")
        {
            WorkingDirectory = RepoRoot.Find(),
            RedirectStandardInput = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            StandardInputEncoding = new UTF8Encoding(false),
            StandardOutputEncoding = new UTF8Encoding(false),
            UseShellExecute = false
        };
        start.ArgumentList.Add("exec");
        start.ArgumentList.Add(RepoRoot.AppDll);
        foreach (var arg in args)
            start.ArgumentList.Add(arg);
        foreach (var name in new[] { "ATLASSIAN_SITE_URL", "ATLASSIAN_ACCOUNT_EMAIL", "ATLASSIAN_API_TOKEN", "ATLASSIAN_ALLOW_DELETE" })
            start.Environment.Remove(name);
        foreach (var pair in environment)
        {
            if (pair.Value is null)
                start.Environment.Remove(pair.Key);
            else
                start.Environment[pair.Key] = pair.Value;
        }

        var process = Process.Start(start) ?? throw new InvalidOperationException("The server process did not start.");
        var app = new StdioApp(process);
        process.ErrorDataReceived += (_, eventArgs) =>
        {
            if (eventArgs.Data is null)
                return;
            lock (app._errors)
                app._errors.AppendLine(eventArgs.Data);
        };
        process.BeginErrorReadLine();
        return app;
    }

    public async Task<JsonElement> RequestAsync(int id, string method, object parameters)
    {
        await SendAsync(new { jsonrpc = "2.0", id, method, @params = parameters });
        using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(30));
        while (true)
        {
            string? line;
            try
            {
                line = await _process.StandardOutput.ReadLineAsync(timeout.Token);
            }
            catch (OperationCanceledException)
            {
                throw new TimeoutException($"No response to {method}. {Errors}");
            }

            if (line is null)
                throw new InvalidOperationException($"The server closed stdout before answering {method}. {Errors}");
            _stdout.Add(line);
            using var message = JsonDocument.Parse(line);
            if (message.RootElement.TryGetProperty("id", out var answered) && answered.ValueKind == JsonValueKind.Number && answered.GetInt32() == id)
                return message.RootElement.Clone();
        }
    }

    public Task NotifyAsync(string method) => SendAsync(new { jsonrpc = "2.0", method });

    public async Task<int> CloseAsync()
    {
        _process.StandardInput.Close();
        using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(15));
        try
        {
            while (await _process.StandardOutput.ReadLineAsync(timeout.Token) is { } line)
                _stdout.Add(line);
            await _process.WaitForExitAsync(timeout.Token);
        }
        catch (OperationCanceledException)
        {
            throw new TimeoutException($"The process did not exit after stdin closed. {Errors}");
        }

        return _process.ExitCode;
    }

    public async ValueTask DisposeAsync()
    {
        if (!_process.HasExited)
        {
            _process.Kill(entireProcessTree: true);
            await _process.WaitForExitAsync();
        }

        _process.Dispose();
    }

    private async Task SendAsync(object message)
    {
        await _process.StandardInput.WriteLineAsync(JsonSerializer.Serialize(message));
        await _process.StandardInput.FlushAsync();
    }
}

public static class PageAssertions
{
    public static bool ButtonEnabled(string html, string id)
    {
        var marker = $"id=\"{id}\"";
        var index = html.IndexOf(marker, StringComparison.Ordinal);
        Assert.True(index >= 0, $"Missing button {id}.");
        var start = html.LastIndexOf("<button", index, StringComparison.Ordinal);
        var end = html.IndexOf('>', index);
        var tag = html[start..end];
        return !tag.Contains("disabled", StringComparison.Ordinal);
    }
}
