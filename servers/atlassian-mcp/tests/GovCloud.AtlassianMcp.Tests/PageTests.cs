using System.Net;
using System.Net.Sockets;

namespace GovCloud.AtlassianMcp.Tests;

public sealed class PageTests
{
    [Fact]
    public async Task A_page_without_configuration_disables_every_button_and_has_no_inputs()
    {
        var pagePort = SiteStandIn.FreePort();
        var mcpPort = SiteStandIn.FreePort();
        await using var app = await RunningApp.StartAsync(Env(pagePort, mcpPort, "https://example.atlassian-us-gov-mod.net", "person@example.com", null));

        var html = await app.GetPageAsync();

        Assert.Contains("id=\"state\">Stopped", html, StringComparison.Ordinal);
        Assert.Contains("class=\"warning\" role=\"alert\"", html, StringComparison.Ordinal);
        Assert.Contains("Server cannot be started until ATLASSIAN_API_TOKEN is set.", html, StringComparison.Ordinal);
        Assert.DoesNotContain("id=\"status-sentence\"", html, StringComparison.Ordinal);
        Assert.False(PageAssertions.ButtonEnabled(html, "start"));
        Assert.False(PageAssertions.ButtonEnabled(html, "stop"));
        Assert.False(PageAssertions.ButtonEnabled(html, "restart"));
        Assert.DoesNotContain("<input", html, StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public async Task The_page_lists_tools_and_hides_the_token()
    {
        var pagePort = SiteStandIn.FreePort();
        var mcpPort = SiteStandIn.FreePort();
        const string token = "super-secret-token-value";
        await using var app = await RunningApp.StartAsync(Env(
            pagePort,
            mcpPort,
            "https://example.atlassian-us-gov-mod.net",
            "person@example.com",
            token));

        var html = await app.GetPageAsync();

        Assert.DoesNotContain("class=\"warning\"", html, StringComparison.Ordinal);
        Assert.Contains("id=\"site-host\">example.atlassian-us-gov-mod.net", html, StringComparison.Ordinal);
        Assert.Contains($"id=\"mcp-url\">http://127.0.0.1:{mcpPort}/mcp", html, StringComparison.Ordinal);
        Assert.Contains("<h1>Status</h1>", html, StringComparison.Ordinal);
        Assert.Contains("<h1>Tools</h1>", html, StringComparison.Ordinal);
        Assert.Contains("GovCloud Atlassian MCP", html, StringComparison.Ordinal);
        Assert.Contains("<details class=\"card\" name=\"tools\"><summary><span class=\"name\">read_jira</span><span class=\"meta\"><span class=\"count\">", html, StringComparison.Ordinal);
        Assert.Contains("getJiraIssue", html, StringComparison.Ordinal);
        Assert.Contains("searchJiraIssuesUsingJql", html, StringComparison.Ordinal);
        Assert.Contains("searchConfluence", html, StringComparison.Ordinal);
        Assert.DoesNotContain("deleteJiraIssue", html, StringComparison.Ordinal);
        Assert.DoesNotContain("Destructive", html, StringComparison.Ordinal);
        Assert.DoesNotContain(token, html, StringComparison.Ordinal);
        Assert.DoesNotContain("person@example.com", html, StringComparison.Ordinal);
        Assert.True(PageAssertions.ButtonEnabled(html, "start"));
        Assert.False(PageAssertions.ButtonEnabled(html, "stop"));
    }

    [Fact]
    public async Task Allow_delete_lists_the_delete_tools_as_destructive()
    {
        var pagePort = SiteStandIn.FreePort();
        var mcpPort = SiteStandIn.FreePort();
        var env = Env(pagePort, mcpPort, "https://example.atlassian-us-gov-mod.net", "person@example.com", "token");
        env["ATLASSIAN_ALLOW_DELETE"] = "true";
        await using var app = await RunningApp.StartAsync(env);

        var html = await app.GetPageAsync();

        Assert.Contains("deleteJiraIssue", html, StringComparison.Ordinal);
        Assert.Contains("Destructive", html, StringComparison.Ordinal);
    }

    [Fact]
    public async Task Start_shows_running_after_who_am_i_and_stop_does_not_call_the_site_again()
    {
        await using var site = await SiteStandIn.StartAsync();
        var pagePort = SiteStandIn.FreePort();
        var mcpPort = SiteStandIn.FreePort();
        await using var app = await RunningApp.StartAsync(Env(pagePort, mcpPort, site.BaseUrl, "person@example.com", "token"));

        var running = await app.PostAsync("/start");
        Assert.Contains("id=\"state\">Running", running, StringComparison.Ordinal);
        Assert.Equal(1, site.Calls);
        using (var probe = new TcpClient())
            await probe.ConnectAsync(IPAddress.Loopback, mcpPort);

        var stopped = await app.PostAsync("/stop");
        Assert.Contains("id=\"state\">Stopped", stopped, StringComparison.Ordinal);
        Assert.Equal(1, site.Calls);
        await Assert.ThrowsAnyAsync<SocketException>(async () =>
        {
            using var probe = new TcpClient();
            await probe.ConnectAsync(IPAddress.Loopback, mcpPort);
        });
    }

    [Theory]
    [InlineData(null, false)]
    [InlineData("true", true)]
    public async Task The_running_http_server_lists_delete_tools_only_when_allowed(string? allowDelete, bool expectDelete)
    {
        await using var site = await SiteStandIn.StartAsync();
        var pagePort = SiteStandIn.FreePort();
        var mcpPort = SiteStandIn.FreePort();
        var env = Env(pagePort, mcpPort, site.BaseUrl, "person@example.com", "token");
        env["ATLASSIAN_ALLOW_DELETE"] = allowDelete;
        await using var app = await RunningApp.StartAsync(env);
        await app.PostAsync("/start");

        using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(10) };
        using var request = new HttpRequestMessage(HttpMethod.Post, $"http://127.0.0.1:{mcpPort}/mcp")
        {
            Content = new StringContent("{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/list\",\"params\":{}}", System.Text.Encoding.UTF8, "application/json")
        };
        request.Headers.Accept.ParseAdd("application/json");
        request.Headers.Accept.ParseAdd("text/event-stream");
        using var response = await http.SendAsync(request);
        var body = await response.Content.ReadAsStringAsync();

        Assert.True(response.IsSuccessStatusCode, body);
        Assert.Contains("\"getJiraIssue\"", body, StringComparison.Ordinal);
        Assert.Equal(expectDelete, body.Contains("\"deleteJiraIssue\"", StringComparison.Ordinal));
    }

    [Fact]
    public async Task A_rejected_who_am_i_leaves_the_server_stopped()
    {
        await using var site = await SiteStandIn.StartAsync();
        site.Status = 401;
        var pagePort = SiteStandIn.FreePort();
        var mcpPort = SiteStandIn.FreePort();
        await using var app = await RunningApp.StartAsync(Env(pagePort, mcpPort, site.BaseUrl, "person@example.com", "token"));

        var html = await app.PostAsync("/start");

        Assert.Contains("id=\"state\">Stopped", html, StringComparison.Ordinal);
        Assert.Contains("The site returned 401.", html, StringComparison.Ordinal);
        Assert.Equal(1, site.Calls);
    }

    [Fact]
    public async Task Restart_while_stopped_does_not_call_the_site()
    {
        await using var site = await SiteStandIn.StartAsync();
        var pagePort = SiteStandIn.FreePort();
        var mcpPort = SiteStandIn.FreePort();
        await using var app = await RunningApp.StartAsync(Env(pagePort, mcpPort, site.BaseUrl, "person@example.com", "token"));

        var html = await app.PostAsync("/restart");

        Assert.Contains("id=\"state\">Stopped", html, StringComparison.Ordinal);
        Assert.Equal(0, site.Calls);
    }

    [Fact]
    public async Task Restart_while_running_checks_the_account_again()
    {
        await using var site = await SiteStandIn.StartAsync();
        var pagePort = SiteStandIn.FreePort();
        var mcpPort = SiteStandIn.FreePort();
        await using var app = await RunningApp.StartAsync(Env(pagePort, mcpPort, site.BaseUrl, "person@example.com", "token"));
        await app.PostAsync("/start");

        var html = await app.PostAsync("/restart");

        Assert.Contains("id=\"state\">Running", html, StringComparison.Ordinal);
        Assert.Equal(2, site.Calls);
    }

    [Fact]
    public async Task Start_when_the_mcp_port_is_taken_leaves_the_page_stopped()
    {
        await using var site = await SiteStandIn.StartAsync();
        var pagePort = SiteStandIn.FreePort();
        var mcpPort = SiteStandIn.FreePort();
        using var blocker = new TcpListener(IPAddress.Loopback, mcpPort);
        blocker.Start();
        await using var app = await RunningApp.StartAsync(Env(pagePort, mcpPort, site.BaseUrl, "person@example.com", "token"));

        var html = await app.PostAsync("/start");

        Assert.Contains("id=\"state\">Stopped", html, StringComparison.Ordinal);
        Assert.Contains("already in use", html, StringComparison.Ordinal);
        Assert.Equal(0, site.Calls);
    }

    [Fact]
    public async Task A_second_process_on_the_same_page_port_exits_already_running()
    {
        var pagePort = SiteStandIn.FreePort();
        var mcpPort = SiteStandIn.FreePort();
        await using var first = await RunningApp.StartAsync(Env(
            pagePort,
            mcpPort,
            "https://example.atlassian-us-gov-mod.net",
            "person@example.com",
            "token"));
        await using var second = await RunningApp.StartAsync(
            Env(pagePort, SiteStandIn.FreePort(), "https://example.atlassian-us-gov-mod.net", "person@example.com", "token"),
            waitForPage: false);

        var code = await second.WaitForExitAsync();

        Assert.Equal(1, code);
        Assert.Contains("already running", second.Output, StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public async Task Start_before_the_account_is_configured_does_not_call_the_site()
    {
        await using var site = await SiteStandIn.StartAsync();
        var pagePort = SiteStandIn.FreePort();
        var mcpPort = SiteStandIn.FreePort();
        await using var app = await RunningApp.StartAsync(Env(pagePort, mcpPort, site.BaseUrl, "person@example.com", null));

        var html = await app.PostAsync("/start");

        Assert.Contains("id=\"state\">Stopped", html, StringComparison.Ordinal);
        Assert.Equal(0, site.Calls);
    }

    private static Dictionary<string, string?> Env(int pagePort, int mcpPort, string site, string? email, string? token) => new()
    {
        ["PAGE_BIND_URL"] = $"http://127.0.0.1:{pagePort}",
        ["MCP_BIND_URL"] = $"http://127.0.0.1:{mcpPort}",
        ["MCP_PUBLIC_URL"] = $"http://127.0.0.1:{mcpPort}/mcp",
        ["ATLASSIAN_SITE_URL"] = site,
        ["ATLASSIAN_ACCOUNT_EMAIL"] = email,
        ["ATLASSIAN_API_TOKEN"] = token,
        ["ATLASSIAN_ALLOW_DELETE"] = null
    };
}
