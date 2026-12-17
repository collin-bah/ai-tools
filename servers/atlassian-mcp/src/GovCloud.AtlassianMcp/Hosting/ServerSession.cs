namespace GovCloud.AtlassianMcp;

public sealed class ServerSession(SiteConfig config, AtlassianClient jira, McpListener mcp)
{
    private readonly SemaphoreSlim _gate = new(1, 1);
    private string? _error;

    public async Task<string> RenderAsync()
    {
        await _gate.WaitAsync();
        try
        {
            return LocalPage.Render(Current());
        }
        finally
        {
            _gate.Release();
        }
    }

    public async Task StartAsync()
    {
        await _gate.WaitAsync();
        try
        {
            await StartCoreAsync();
        }
        finally
        {
            _gate.Release();
        }
    }

    public async Task StopAsync()
    {
        await _gate.WaitAsync();
        try
        {
            await mcp.StopAsync();
        }
        finally
        {
            _gate.Release();
        }
    }

    public async Task RestartAsync()
    {
        await _gate.WaitAsync();
        try
        {
            if (!mcp.IsListening)
                return;
            await mcp.StopAsync();
            await StartCoreAsync();
        }
        finally
        {
            _gate.Release();
        }
    }

    private async Task StartCoreAsync()
    {
        if (mcp.IsListening || !config.IsReady)
            return;

        var started = false;
        try
        {
            await mcp.StartAsync(CancellationToken.None);
            started = true;
            var me = await jira.SendAsync(HttpMethod.Get, "rest/api/3/myself", null, CancellationToken.None);
            if (me.IsSuccess)
            {
                _error = null;
                return;
            }

            _error = me.Status == 0
                ? "The site could not be reached."
                : $"The site returned {me.Status}.";
        }
        catch (Exception ex) when (AddressInUse(ex))
        {
            _error = "The MCP address is already in use.";
        }
        catch (Exception)
        {
            _error = "The site could not be reached.";
        }

        if (started)
            await mcp.StopAsync();
    }

    private PageModel Current()
    {
        var running = mcp.IsListening;
        var sentence = _error
            ?? (running || config.IsReady
                ? ""
                : config.Problem
                    ?? $"Server cannot be started until {config.MissingNames} {(config.Missing.Count == 1 ? "is" : "are")} set.");
        return new PageModel(
            running ? "Running" : "Stopped",
            sentence,
            running ? "running" : "stopped",
            Start: !running && config.IsReady,
            Stop: running,
            Restart: running,
            config.SiteHost,
            config.McpPublicUrl,
            ToolCatalog.List(config));
    }

    private static bool AddressInUse(Exception ex)
    {
        for (Exception? current = ex; current is not null; current = current.InnerException)
        {
            if (current is System.Net.Sockets.SocketException socket &&
                socket.SocketErrorCode == System.Net.Sockets.SocketError.AddressAlreadyInUse)
                return true;
            if (current.Message.Contains("address already in use", StringComparison.OrdinalIgnoreCase))
                return true;
        }

        return false;
    }
}

public sealed record PageModel(
    string State,
    string Sentence,
    string StateClass,
    bool Start,
    bool Stop,
    bool Restart,
    string SiteHost,
    string McpUrl,
    IReadOnlyList<ToolInfo> Tools);
