using System.ComponentModel;
using ModelContextProtocol.Server;

namespace GovCloud.AtlassianMcp;

[McpServerToolType]
public sealed class JiraSearchTools(AtlassianClient jira)
{
    [McpServerTool(Name = "searchJiraIssuesUsingJql", ReadOnly = true, Destructive = false)]
    [Description("Search work items using JQL.")]
    [CatalogGroup("search_jira")]
    public Task<string> SearchJiraIssuesUsingJql(
        string jql,
        int? maxResults = null,
        string? nextPageToken = null,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.SearchJqlAsync(jql, maxResults, nextPageToken, cancellationToken);
    }
}
