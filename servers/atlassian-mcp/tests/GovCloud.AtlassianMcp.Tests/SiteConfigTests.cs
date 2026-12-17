namespace GovCloud.AtlassianMcp.Tests;

public sealed class SiteConfigTests
{
    [Fact]
    public void Missing_values_are_named_and_the_site_is_not_ready()
    {
        var config = SiteConfig.From(" ", "", null, null, null, null);

        Assert.False(config.IsReady);
        Assert.Equal(["ATLASSIAN_SITE_URL", "ATLASSIAN_ACCOUNT_EMAIL", "ATLASSIAN_API_TOKEN"], config.Missing);
    }

    [Fact]
    public void A_ready_site_exposes_the_host_and_the_mcp_path()
    {
        var config = SiteConfig.From(
            "https://example.atlassian-us-gov-mod.net/",
            "person@example.com",
            "token",
            null,
            null,
            null);

        Assert.True(config.IsReady);
        Assert.Equal("example.atlassian-us-gov-mod.net", config.SiteHost);
        Assert.Equal("http://127.0.0.1:19000/mcp", config.McpPublicUrl);
        Assert.Equal("/mcp", config.McpPath);
        Assert.Equal("http://127.0.0.1:19000", config.McpBindUrl);
        Assert.Equal("http://127.0.0.1:18080", config.PageBindUrl);
    }

    [Fact]
    public void A_url_with_credentials_is_rejected()
    {
        var config = SiteConfig.From(
            "https://user:secret@example.atlassian-us-gov-mod.net",
            "person@example.com",
            "token",
            null,
            null,
            null);

        Assert.False(config.IsReady);
        Assert.Equal("ATLASSIAN_SITE_URL must not include a username or password.", config.Problem);
    }
}
