using System.Net;
using System.Text;

namespace GovCloud.AtlassianMcp.Tests;

public sealed class AtlassianClientTests
{
    [Fact]
    public async Task Requests_send_basic_auth_for_the_email_and_token()
    {
        var recorder = new RecordingHandler(_ => Response(200, "{\"displayName\":\"Ada\"}"));
        var client = Client(recorder);

        var body = await client.GetAsync("rest/api/3/myself", CancellationToken.None);

        Assert.Equal("{\"displayName\":\"Ada\"}", body);
        var call = Assert.Single(recorder.Calls);
        Assert.Equal("GET", call.Method);
        Assert.Equal("/rest/api/3/myself", call.Path);
        var expected = Convert.ToBase64String(Encoding.UTF8.GetBytes("person@example.com:secret-token"));
        Assert.Equal("Basic " + expected, call.Authorization);
    }

    [Fact]
    public async Task Jql_search_falls_back_when_the_new_endpoint_is_missing()
    {
        var count = 0;
        var recorder = new RecordingHandler(call =>
        {
            count++;
            return call.Path.EndsWith("/search/jql", StringComparison.Ordinal)
                ? Response(404, "missing")
                : Response(200, "{\"issues\":[]}");
        });
        var client = Client(recorder);

        var body = await client.SearchJqlAsync("project = ABC", 10, null, CancellationToken.None);

        Assert.Equal("{\"issues\":[]}", body);
        Assert.Equal(2, count);
        Assert.Equal("/rest/api/3/search/jql", recorder.Calls[0].Path);
        Assert.Equal("/rest/api/3/search", recorder.Calls[1].Path);
        Assert.Contains("\"jql\":\"project = ABC\"", recorder.Calls[1].Body, StringComparison.Ordinal);
    }

    [Fact]
    public async Task Get_issue_create_issue_and_delete_issue_use_the_issue_resource()
    {
        var recorder = new RecordingHandler(_ => Response(200, "{\"key\":\"ABC-1\"}"));
        var config = ReadyConfig();
        var client = AtlassianClient.ForTests(config, recorder);
        var read = new JiraReadTools(client);
        var write = new JiraWriteTools(client);
        var delete = new JiraDeleteTools(client);

        await read.GetJiraIssue("ABC-1");
        await write.CreateJiraIssue("ABC", "Task", "Write the guide");
        await delete.DeleteJiraIssue("ABC-1");

        Assert.Equal("/rest/api/3/issue/ABC-1", recorder.Calls[0].Path);
        Assert.Equal("POST", recorder.Calls[1].Method);
        Assert.Equal("/rest/api/3/issue", recorder.Calls[1].Path);
        Assert.Contains("\"summary\":\"Write the guide\"", recorder.Calls[1].Body, StringComparison.Ordinal);
        Assert.Equal("DELETE", recorder.Calls[2].Method);
        Assert.Equal("/rest/api/3/issue/ABC-1", recorder.Calls[2].Path);
    }

    [Fact]
    public async Task Confluence_search_and_create_use_the_wiki_api()
    {
        var recorder = new RecordingHandler(_ => Response(200, "{\"results\":[]}"));
        var tools = new ConfluenceTools(Client(recorder));

        await tools.SearchConfluence("type = page");
        await tools.CreateConfluenceContent("123", "Notes", "<p>Hello</p>");

        Assert.Equal("/wiki/rest/api/search?cql=type%20%3D%20page", recorder.Calls[0].Path);
        Assert.Equal("POST", recorder.Calls[1].Method);
        Assert.Equal("/wiki/api/v2/pages", recorder.Calls[1].Path);
    }

    [Fact]
    public async Task A_network_failure_is_a_short_sentence()
    {
        var recorder = new RecordingHandler(_ => throw new HttpRequestException("no route"));
        var client = Client(recorder);

        var body = await client.GetAsync("rest/api/3/myself", CancellationToken.None);

        Assert.Equal("The site could not be reached.", body);
        Assert.DoesNotContain("secret-token", body, StringComparison.Ordinal);
    }

    private static AtlassianClient Client(HttpMessageHandler handler) =>
        AtlassianClient.ForTests(ReadyConfig(), handler);

    private static SiteConfig ReadyConfig() => SiteConfig.From(
        "https://example.atlassian-us-gov-mod.net",
        "person@example.com",
        "secret-token",
        null,
        null,
        null);

    private static HttpResponseMessage Response(int status, string body) =>
        new((HttpStatusCode)status) { Content = new StringContent(body, Encoding.UTF8, "application/json") };

    private sealed class RecordingHandler(Func<RecordedCall, HttpResponseMessage> respond) : HttpMessageHandler
    {
        public List<RecordedCall> Calls { get; } = [];

        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            var body = request.Content is null ? null : await request.Content.ReadAsStringAsync(cancellationToken);
            var call = new RecordedCall(
                request.Method.Method,
                request.RequestUri?.PathAndQuery ?? "",
                body,
                request.Headers.Authorization?.ToString());
            Calls.Add(call);
            return respond(call);
        }
    }

    private sealed record RecordedCall(string Method, string Path, string? Body, string? Authorization);
}
