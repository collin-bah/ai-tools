using ModelContextProtocol.AspNetCore;

namespace GovCloud.AtlassianMcp;

public sealed class McpListener : IAsyncDisposable
{
    private readonly AtlassianClient _client;
    private readonly SiteConfig _config;
    private WebApplication? _app;

    public McpListener(AtlassianClient client, SiteConfig config)
    {
        _client = client;
        _config = config;
    }

    public bool IsListening { get; private set; }

    public async Task StartAsync(CancellationToken cancellationToken)
    {
        if (IsListening)
            return;

        var builder = WebApplication.CreateBuilder();
        builder.WebHost.PreferHostingUrls(false);
        builder.WebHost.UseUrls(_config.McpBindUrl);
        builder.Logging.SetMinimumLevel(LogLevel.Warning);
        builder.Services.AddSingleton(_config);
        builder.Services.AddSingleton(_client);
        builder.Services.AddMcpServer()
            .WithHttpTransport(options => options.SessionMode = HttpServerSessionMode.Stateless)
            .WithAtlassianTools(_config);

        var app = builder.Build();
        app.MapMcp(_config.McpPath);
        try
        {
            await app.StartAsync(cancellationToken);
        }
        catch
        {
            await app.DisposeAsync();
            throw;
        }

        _app = app;
        IsListening = true;
    }

    public async Task StopAsync()
    {
        if (_app is null)
            return;

        await _app.StopAsync();
        await _app.DisposeAsync();
        _app = null;
        IsListening = false;
    }

    public async ValueTask DisposeAsync() => await StopAsync();
}
