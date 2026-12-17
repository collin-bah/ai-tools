using System.Net.Sockets;
using GovCloud.AtlassianMcp;

var envFileAt = Array.IndexOf(args, "--env-file");
if (envFileAt >= 0)
{
    if (envFileAt + 1 >= args.Length)
    {
        Console.Error.WriteLine("--env-file needs a path.");
        return 2;
    }

    var envFile = Path.GetFullPath(args[envFileAt + 1]);
    if (!EnvFile.Load(envFile))
        Console.Error.WriteLine($"The env file {envFile} does not exist.");
}

var config = SiteConfig.FromEnvironment();

if (args.Contains("--stdio"))
{
    await RunStdioAsync(config);
    return 0;
}

var builder = WebApplication.CreateBuilder(args);
builder.WebHost.PreferHostingUrls(false);
builder.WebHost.UseUrls(config.PageBindUrl);
builder.Logging.SetMinimumLevel(LogLevel.Warning);
builder.Services.AddSingleton(config);
builder.Services.AddSingleton<AtlassianClient>();
builder.Services.AddSingleton<McpListener>();
builder.Services.AddSingleton<ServerSession>();

var app = builder.Build();
app.MapGet("/", async (ServerSession session) => Results.Content(await session.RenderAsync(), "text/html; charset=utf-8"));
app.MapPost("/start", async (ServerSession session) =>
{
    await session.StartAsync();
    return SeeOther();
});
app.MapPost("/stop", async (ServerSession session) =>
{
    await session.StopAsync();
    return SeeOther();
});
app.MapPost("/restart", async (ServerSession session) =>
{
    await session.RestartAsync();
    return SeeOther();
});

var lifetime = app.Services.GetRequiredService<IHostApplicationLifetime>();
var listener = app.Services.GetRequiredService<McpListener>();
lifetime.ApplicationStopping.Register(() => listener.StopAsync().GetAwaiter().GetResult());

try
{
    app.Run();
    return 0;
}
catch (Exception ex) when (AddressInUse(ex))
{
    Console.WriteLine("The server is already running.");
    return 1;
}

static async Task RunStdioAsync(SiteConfig config)
{
    var builder = Host.CreateEmptyApplicationBuilder(new HostApplicationBuilderSettings());
    builder.Logging.AddConsole(options => options.LogToStandardErrorThreshold = LogLevel.Trace);
    builder.Logging.SetMinimumLevel(LogLevel.Warning);
    builder.Services.AddSingleton(config);
    builder.Services.AddSingleton<AtlassianClient>();
    builder.Services.AddMcpServer()
        .WithStdioServerTransport()
        .WithAtlassianTools(config);
    await builder.Build().RunAsync();
}

static IResult SeeOther() => Results.Redirect("/", permanent: false, preserveMethod: false);

static bool AddressInUse(Exception ex)
{
    for (Exception? current = ex; current is not null; current = current.InnerException)
    {
        if (current is SocketException socket && socket.SocketErrorCode == SocketError.AddressAlreadyInUse)
            return true;
        if (current.Message.Contains("address already in use", StringComparison.OrdinalIgnoreCase))
            return true;
    }

    return false;
}

public partial class Program;
