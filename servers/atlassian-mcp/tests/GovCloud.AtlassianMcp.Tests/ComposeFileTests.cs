namespace GovCloud.AtlassianMcp.Tests;

public sealed class ComposeFileTests
{
    [Fact]
    public void Compose_listens_on_the_host_and_keeps_secrets_out_of_the_file()
    {
        var root = RepoRoot.Find();
        var compose = File.ReadAllText(Path.Combine(root, "compose.yaml"));
        var dockerfile = File.ReadAllText(Path.Combine(root, "Dockerfile"));
        var example = File.ReadAllText(Path.Combine(root, ".env.example"));

        Assert.Contains("build:", compose);
        Assert.DoesNotContain("image:", compose);
        Assert.Contains("env_file: .env", compose);
        Assert.Contains("network_mode: host", compose);
        Assert.Contains("PAGE_BIND_URL: http://127.0.0.1:18080", compose);
        Assert.Contains("MCP_BIND_URL: http://127.0.0.1:19000", compose);
        Assert.DoesNotContain("18080:18080", compose);
        Assert.DoesNotContain("19000:19000", compose);
        Assert.DoesNotContain("ATLASSIAN_API_TOKEN", compose);
        Assert.DoesNotContain("atlassian-us-gov-mod.net", compose);
        Assert.Contains("dotnet publish", dockerfile);
        Assert.Contains("ENV PAGE_BIND_URL=http://127.0.0.1:18080", dockerfile);
        Assert.Contains("ENV MCP_BIND_URL=http://127.0.0.1:19000", dockerfile);
        Assert.Contains("mcr.microsoft.com/dotnet/sdk:10.0", dockerfile);
        Assert.Contains("mcr.microsoft.com/dotnet/aspnet:10.0", dockerfile);
        Assert.Contains("[\"dotnet\", \"atlassian-mcp.dll\"]", dockerfile);
        Assert.Contains("ATLASSIAN_SITE_URL=\n", example.ReplaceLineEndings("\n"));
        Assert.Contains("ATLASSIAN_API_TOKEN=", example);
    }
}
