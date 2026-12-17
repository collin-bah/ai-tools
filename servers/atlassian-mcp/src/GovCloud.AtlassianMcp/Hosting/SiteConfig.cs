namespace GovCloud.AtlassianMcp;

public sealed class SiteConfig
{
    public const string DefaultMcpPublicUrl = "http://127.0.0.1:19000/mcp";
    public const string DefaultPageBindUrl = "http://127.0.0.1:18080";

    private SiteConfig(
        string baseUrl,
        string email,
        string apiToken,
        string mcpPublicUrl,
        string pageBindUrl,
        string mcpBindUrl,
        string mcpPath,
        bool isReady,
        string? problem,
        IReadOnlyList<string> missing,
        bool allowDelete)
    {
        BaseUrl = baseUrl;
        Email = email;
        ApiToken = apiToken;
        McpPublicUrl = mcpPublicUrl;
        PageBindUrl = pageBindUrl;
        McpBindUrl = mcpBindUrl;
        McpPath = mcpPath;
        IsReady = isReady;
        Problem = problem;
        Missing = missing;
        AllowDelete = allowDelete;
    }

    public string BaseUrl { get; }
    public string Email { get; }
    public string ApiToken { get; }
    public string McpPublicUrl { get; }
    public string PageBindUrl { get; }
    public string McpBindUrl { get; }
    public string McpPath { get; }
    public bool IsReady { get; }
    public string? Problem { get; }
    public IReadOnlyList<string> Missing { get; }
    public bool AllowDelete { get; }

    public string SiteHost =>
        IsReady ? new Uri(BaseUrl).Host : "Not configured";

    public string MissingNames => Missing.Count switch
    {
        0 => "",
        1 => Missing[0],
        2 => $"{Missing[0]} and {Missing[1]}",
        _ => string.Join(", ", Missing.Take(Missing.Count - 1)) + ", and " + Missing[^1]
    };

    public string NotReadyReason =>
        Problem ?? $"{MissingNames} {(Missing.Count == 1 ? "is" : "are")} not set.";

    public static SiteConfig FromEnvironment() => From(
        Environment.GetEnvironmentVariable("ATLASSIAN_SITE_URL"),
        Environment.GetEnvironmentVariable("ATLASSIAN_ACCOUNT_EMAIL"),
        Environment.GetEnvironmentVariable("ATLASSIAN_API_TOKEN"),
        Environment.GetEnvironmentVariable("MCP_PUBLIC_URL"),
        Environment.GetEnvironmentVariable("PAGE_BIND_URL"),
        Environment.GetEnvironmentVariable("MCP_BIND_URL"),
        Environment.GetEnvironmentVariable("ATLASSIAN_ALLOW_DELETE"));

    public static SiteConfig From(
        string? baseUrl,
        string? email,
        string? apiToken,
        string? mcpPublicUrl,
        string? pageBindUrl,
        string? mcpBindUrl,
        string? allowDelete = null)
    {
        var missing = new List<string>();
        if (string.IsNullOrWhiteSpace(baseUrl))
            missing.Add("ATLASSIAN_SITE_URL");
        if (string.IsNullOrWhiteSpace(email))
            missing.Add("ATLASSIAN_ACCOUNT_EMAIL");
        if (string.IsNullOrWhiteSpace(apiToken))
            missing.Add("ATLASSIAN_API_TOKEN");

        var site = (baseUrl ?? "").Trim().TrimEnd('/');
        var account = (email ?? "").Trim();
        var token = (apiToken ?? "").Trim();
        var mcpPublic = string.IsNullOrWhiteSpace(mcpPublicUrl) ? DefaultMcpPublicUrl : mcpPublicUrl.Trim();
        var pageBind = string.IsNullOrWhiteSpace(pageBindUrl) ? DefaultPageBindUrl : pageBindUrl.Trim();

        string? problem = null;
        var ready = missing.Count == 0;
        if (ready && !IsAbsoluteHttp(site, out problem))
            ready = false;

        if (!Uri.TryCreate(mcpPublic, UriKind.Absolute, out var mcpUri) ||
            (mcpUri.Scheme != Uri.UriSchemeHttp && mcpUri.Scheme != Uri.UriSchemeHttps))
        {
            mcpUri = new Uri(DefaultMcpPublicUrl);
            mcpPublic = DefaultMcpPublicUrl;
        }

        var path = mcpUri.AbsolutePath;
        if (path.Length > 1)
            path = path.TrimEnd('/');
        if (path.Length <= 1)
            path = "/mcp";

        var bind = string.IsNullOrWhiteSpace(mcpBindUrl)
            ? $"http://127.0.0.1:{mcpUri.Port}"
            : mcpBindUrl.Trim();

        var delete = string.Equals(allowDelete?.Trim(), "true", StringComparison.OrdinalIgnoreCase);

        return new SiteConfig(site, account, token, mcpPublic, pageBind, bind, path, ready, problem, missing, delete);
    }

    private static bool IsAbsoluteHttp(string value, out string? problem)
    {
        problem = null;
        if (!Uri.TryCreate(value, UriKind.Absolute, out var uri) ||
            (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps) ||
            string.IsNullOrEmpty(uri.Host))
        {
            problem = "ATLASSIAN_SITE_URL must be an absolute http or https URL.";
            return false;
        }

        if (!string.IsNullOrEmpty(uri.UserInfo))
        {
            problem = "ATLASSIAN_SITE_URL must not include a username or password.";
            return false;
        }

        return true;
    }
}
