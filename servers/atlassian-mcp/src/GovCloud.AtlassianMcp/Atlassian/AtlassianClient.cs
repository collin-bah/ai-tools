using System.Net.Http.Headers;
using System.Text;
using System.Text.Json.Nodes;

namespace GovCloud.AtlassianMcp;

public sealed class AtlassianClient
{
    private readonly HttpClient _http;
    private readonly SiteConfig _config;

    public AtlassianClient(SiteConfig config)
        : this(config, new HttpClient(new HttpClientHandler { AllowAutoRedirect = false }, disposeHandler: true))
    {
    }

    public static AtlassianClient ForTests(SiteConfig config, HttpMessageHandler handler) =>
        new(config, new HttpClient(handler, disposeHandler: true));

    private AtlassianClient(SiteConfig config, HttpClient http)
    {
        _config = config;
        _http = http;
        _http.Timeout = TimeSpan.FromSeconds(20);
        if (!config.IsReady)
            return;

        _http.BaseAddress = new Uri(config.BaseUrl.TrimEnd('/') + "/");
        var raw = Encoding.UTF8.GetBytes($"{config.Email}:{config.ApiToken}");
        _http.DefaultRequestHeaders.Authorization =
            new AuthenticationHeaderValue("Basic", Convert.ToBase64String(raw));
        _http.DefaultRequestHeaders.Accept.ParseAdd("application/json");
    }

    public string BaseUrl => _config.BaseUrl;

    public Task<string> GetAsync(string path, CancellationToken cancellationToken) =>
        SendJsonAsync(HttpMethod.Get, path, null, cancellationToken);

    public Task<string> SendJsonAsync(HttpMethod method, string path, string? json, CancellationToken cancellationToken) =>
        Complete(SendAsync(method, path, json, cancellationToken));

    public async Task<ApiResponse> SendAsync(HttpMethod method, string path, string? json, CancellationToken cancellationToken)
    {
        try
        {
            using var request = new HttpRequestMessage(method, path);
            if (json is not null)
                request.Content = new StringContent(json, Encoding.UTF8, "application/json");
            using var response = await _http.SendAsync(request, cancellationToken);
            var body = await response.Content.ReadAsStringAsync(cancellationToken);
            return new ApiResponse((int)response.StatusCode, body);
        }
        catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException)
        {
            return new ApiResponse(0, "");
        }
    }

    public async Task<string> SearchJqlAsync(string jql, int? maxResults, string? nextPageToken, CancellationToken cancellationToken)
    {
        var modern = new JsonObject { ["jql"] = jql };
        if (maxResults is not null)
            modern["maxResults"] = maxResults.Value;
        if (!string.IsNullOrWhiteSpace(nextPageToken))
            modern["nextPageToken"] = nextPageToken;

        var first = await SendAsync(HttpMethod.Post, "rest/api/3/search/jql", modern.ToJsonString(), cancellationToken);
        if (first.Status != 404)
            return first.ForTool();

        var legacy = new JsonObject
        {
            ["jql"] = jql,
            ["startAt"] = 0,
            ["maxResults"] = maxResults ?? 50
        };
        var second = await SendAsync(HttpMethod.Post, "rest/api/3/search", legacy.ToJsonString(), cancellationToken);
        return second.ForTool();
    }

    public async Task<string> UploadAsync(string issueIdOrKey, string filePath, CancellationToken cancellationToken)
    {
        if (!File.Exists(filePath))
            return $"File not found: {filePath}";

        try
        {
            await using var stream = File.OpenRead(filePath);
            using var content = new MultipartFormDataContent();
            var file = new StreamContent(stream);
            file.Headers.ContentType = new MediaTypeHeaderValue("application/octet-stream");
            content.Add(file, "file", Path.GetFileName(filePath));

            using var request = new HttpRequestMessage(
                HttpMethod.Post,
                $"rest/api/3/issue/{Uri.EscapeDataString(issueIdOrKey)}/attachments")
            {
                Content = content
            };
            request.Headers.TryAddWithoutValidation("X-Atlassian-Token", "no-check");
            using var response = await _http.SendAsync(request, cancellationToken);
            var body = await response.Content.ReadAsStringAsync(cancellationToken);
            return new ApiResponse((int)response.StatusCode, body).ForTool();
        }
        catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException or IOException)
        {
            return "The site could not be reached.";
        }
    }

    private static async Task<string> Complete(Task<ApiResponse> call) => (await call).ForTool();
}

public readonly record struct ApiResponse(int Status, string Body)
{
    public bool IsSuccess => Status is >= 200 and <= 299;

    public string ForTool()
    {
        if (Status == 0)
            return "The site could not be reached.";
        if (IsSuccess)
            return Body.Length == 0 ? "{}" : Body;
        var detail = Body.Length <= 500 ? Body : Body[..500];
        return string.IsNullOrWhiteSpace(detail)
            ? $"The site returned {Status}."
            : $"The site returned {Status}. {detail}";
    }
}
