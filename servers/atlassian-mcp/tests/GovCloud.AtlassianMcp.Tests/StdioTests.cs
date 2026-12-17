using System.Text.Json;

namespace GovCloud.AtlassianMcp.Tests;

public sealed class StdioTests : IDisposable
{
    private readonly string _envFile = Path.Combine(Path.GetTempPath(), $"atlassian-mcp-{Guid.NewGuid():N}.env");

    [Fact]
    public async Task Stdio_serves_tools_from_the_env_file_and_writes_only_json_rpc_to_stdout()
    {
        await using var site = await SiteStandIn.StartAsync();
        File.WriteAllText(_envFile, $"""
            # account
            ATLASSIAN_SITE_URL={site.BaseUrl}
            ATLASSIAN_ACCOUNT_EMAIL="person@example.com"
            ATLASSIAN_API_TOKEN=token
            """);
        await using var app = StdioApp.Start(new Dictionary<string, string?>(), "--stdio", "--env-file", _envFile);

        await InitializeAsync(app);
        var names = ToolNames(await app.RequestAsync(2, "tools/list", new { }));
        var call = await app.RequestAsync(3, "tools/call", new { name = "getJiraCurrentUser", arguments = new { } });
        var code = await app.CloseAsync();

        Assert.Equal(ToolCatalogTests.Expected.OrderBy(name => name, StringComparer.Ordinal), names);
        Assert.False(call.GetProperty("result").TryGetProperty("isError", out var isError) && isError.GetBoolean());
        Assert.Contains("\"displayName\":\"Test\"", Text(call), StringComparison.Ordinal);
        Assert.Equal(1, site.Calls);
        Assert.Equal(0, code);
        Assert.NotEmpty(app.Stdout);
        Assert.All(app.Stdout, line =>
        {
            using var message = JsonDocument.Parse(line);
            Assert.Equal("2.0", message.RootElement.GetProperty("jsonrpc").GetString());
        });
    }

    [Theory]
    [InlineData(null, true)]
    [InlineData("false", false)]
    public async Task The_env_file_enables_delete_tools_unless_the_environment_overrides_it(string? environmentValue, bool expectDelete)
    {
        File.WriteAllText(_envFile, "ATLASSIAN_ALLOW_DELETE=true\n");
        var environment = new Dictionary<string, string?> { ["ATLASSIAN_ALLOW_DELETE"] = environmentValue };
        await using var app = StdioApp.Start(environment, "--stdio", "--env-file", _envFile);

        await InitializeAsync(app);
        var names = ToolNames(await app.RequestAsync(2, "tools/list", new { }));

        Assert.Equal(expectDelete, ToolCatalogTests.DeleteTools.All(names.Contains));
        Assert.Equal(expectDelete, ToolCatalogTests.DeleteTools.Any(names.Contains));
    }

    [Fact]
    public async Task A_tool_call_without_configuration_names_the_missing_variables()
    {
        File.WriteAllText(_envFile, "ATLASSIAN_SITE_URL=https://example.atlassian-us-gov-mod.net\n");
        await using var app = StdioApp.Start(new Dictionary<string, string?>(), "--stdio", "--env-file", _envFile);

        await InitializeAsync(app);
        var names = ToolNames(await app.RequestAsync(2, "tools/list", new { }));
        var call = await app.RequestAsync(3, "tools/call", new { name = "getJiraIssue", arguments = new { issueIdOrKey = "ABC-1" } });

        Assert.Contains("getJiraIssue", names);
        Assert.True(call.GetProperty("result").GetProperty("isError").GetBoolean());
        Assert.Contains("ATLASSIAN_ACCOUNT_EMAIL and ATLASSIAN_API_TOKEN are not set.", Text(call), StringComparison.Ordinal);
        Assert.Equal(0, await app.CloseAsync());
    }

    public void Dispose() => File.Delete(_envFile);

    private static async Task InitializeAsync(StdioApp app)
    {
        var initialize = await app.RequestAsync(1, "initialize", new
        {
            protocolVersion = "2025-06-18",
            capabilities = new { },
            clientInfo = new { name = "tests", version = "1.0" }
        });
        Assert.True(initialize.GetProperty("result").TryGetProperty("serverInfo", out _));
        await app.NotifyAsync("notifications/initialized");
    }

    private static List<string> ToolNames(JsonElement response) =>
        response.GetProperty("result").GetProperty("tools").EnumerateArray()
            .Select(tool => tool.GetProperty("name").GetString()!)
            .OrderBy(name => name, StringComparer.Ordinal)
            .ToList();

    private static string Text(JsonElement response) =>
        string.Concat(response.GetProperty("result").GetProperty("content").EnumerateArray()
            .Select(block => block.GetProperty("text").GetString()));
}
