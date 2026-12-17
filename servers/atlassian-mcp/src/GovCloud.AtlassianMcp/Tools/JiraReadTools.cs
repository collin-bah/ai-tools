using System.ComponentModel;
using System.Text.Json.Nodes;
using ModelContextProtocol.Server;

namespace GovCloud.AtlassianMcp;

[McpServerToolType]
public sealed class JiraReadTools(AtlassianClient jira)
{
    [McpServerTool(Name = "getJiraIssue", ReadOnly = true, Destructive = false)]
    [Description("Get a work item by ID or key.")]
    [CatalogGroup("read_jira")]
    public Task<string> GetJiraIssue(
        string issueIdOrKey,
        string? fields = null,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.GetAsync(AtlassianPaths.Q(AtlassianPaths.Issue(issueIdOrKey), ("fields", fields)), cancellationToken);
    }

    [McpServerTool(Name = "listJiraProjects", ReadOnly = true, Destructive = false)]
    [Description("Get visible Jira spaces.")]
    [CatalogGroup("read_jira")]
    public Task<string> ListJiraProjects(
        string? query = null,
        int? maxResults = null,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.GetAsync(AtlassianPaths.Q("rest/api/3/project/search", ("query", query), ("maxResults", maxResults?.ToString())), cancellationToken);
    }

    [McpServerTool(Name = "listJiraProjectIssueTypesMetadata", ReadOnly = true, Destructive = false)]
    [Description("Get the available work item types in a space.")]
    [CatalogGroup("read_jira")]
    public Task<string> ListJiraProjectIssueTypesMetadata(
        string projectIdOrKey,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.GetAsync($"rest/api/3/issue/createmeta/{Uri.EscapeDataString(projectIdOrKey)}/issuetypes", cancellationToken);
    }

    [McpServerTool(Name = "getJiraIssueTypeMetaWithFields", ReadOnly = true, Destructive = false)]
    [Description("Get the schema and field metadata for a specific work item type.")]
    [CatalogGroup("read_jira")]
    public Task<string> GetJiraIssueTypeMetaWithFields(
        string projectIdOrKey,
        string issueTypeId,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.GetAsync(
            $"rest/api/3/issue/createmeta/{Uri.EscapeDataString(projectIdOrKey)}/issuetypes/{Uri.EscapeDataString(issueTypeId)}",
            cancellationToken);
    }

    [McpServerTool(Name = "listJiraIssueTransitions", ReadOnly = true, Destructive = false)]
    [Description("Get the available workflow transitions for a work item.")]
    [CatalogGroup("read_jira")]
    public Task<string> ListJiraIssueTransitions(string issueIdOrKey, string? cloudId = null, CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.GetAsync($"{AtlassianPaths.Issue(issueIdOrKey)}/transitions", cancellationToken);
    }

    [McpServerTool(Name = "listJiraIssueLinkTypes", ReadOnly = true, Destructive = false)]
    [Description("Get the available work item link types.")]
    [CatalogGroup("read_jira")]
    public Task<string> ListJiraIssueLinkTypes(string? cloudId = null, CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.GetAsync("rest/api/3/issueLinkType", cancellationToken);
    }

    [McpServerTool(Name = "listJiraIssueRemoteIssueLinks", ReadOnly = true, Destructive = false)]
    [Description("Get the remote links associated with a work item.")]
    [CatalogGroup("read_jira")]
    public Task<string> ListJiraIssueRemoteIssueLinks(string issueIdOrKey, string? cloudId = null, CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.GetAsync($"{AtlassianPaths.Issue(issueIdOrKey)}/remotelink", cancellationToken);
    }

    [McpServerTool(Name = "listJiraIssueWorklogs", ReadOnly = true, Destructive = false)]
    [Description("Get paginated worklogs (logged time) for a work item.")]
    [CatalogGroup("read_jira")]
    public Task<string> ListJiraIssueWorklogs(
        string issueIdOrKey,
        int? startAt = null,
        int? maxResults = null,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.GetAsync(
            AtlassianPaths.Q($"{AtlassianPaths.Issue(issueIdOrKey)}/worklog", ("startAt", startAt?.ToString()), ("maxResults", maxResults?.ToString())),
            cancellationToken);
    }

    [McpServerTool(Name = "lookupJiraAccountId", ReadOnly = true, Destructive = false)]
    [Description("Look up a user account ID by display name or email.")]
    [CatalogGroup("read_jira")]
    public Task<string> LookupJiraAccountId(string query, string? cloudId = null, CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.GetAsync(AtlassianPaths.Q("rest/api/3/user/search", ("query", query)), cancellationToken);
    }

    [McpServerTool(Name = "listJiraIssueAssignableUsers", ReadOnly = true, Destructive = false)]
    [Description("List users assignable to a space or work item.")]
    [CatalogGroup("read_jira")]
    public Task<string> ListJiraIssueAssignableUsers(
        string? projectKey = null,
        string? issueKey = null,
        string? query = null,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.GetAsync(
            AtlassianPaths.Q("rest/api/3/user/assignable/search", ("project", projectKey), ("issueKey", issueKey), ("query", query)),
            cancellationToken);
    }

    [McpServerTool(Name = "listJiraIssueComments", ReadOnly = true, Destructive = false)]
    [Description("Get paginated comments for a work item.")]
    [CatalogGroup("read_jira")]
    public Task<string> ListJiraIssueComments(
        string issueIdOrKey,
        int? startAt = null,
        int? maxResults = null,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.GetAsync(
            AtlassianPaths.Q($"{AtlassianPaths.Issue(issueIdOrKey)}/comment", ("startAt", startAt?.ToString()), ("maxResults", maxResults?.ToString())),
            cancellationToken);
    }

    [McpServerTool(Name = "listJiraIssueChangelogs", ReadOnly = true, Destructive = false)]
    [Description("Get field-change history, paginated oldest-first.")]
    [CatalogGroup("read_jira")]
    public Task<string> ListJiraIssueChangelogs(
        string issueIdOrKey,
        int? startAt = null,
        int? maxResults = null,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.GetAsync(
            AtlassianPaths.Q($"{AtlassianPaths.Issue(issueIdOrKey)}/changelog", ("startAt", startAt?.ToString()), ("maxResults", maxResults?.ToString())),
            cancellationToken);
    }

    [McpServerTool(Name = "getJiraCurrentUser", ReadOnly = true, Destructive = false)]
    [Description("Get details for the current Jira user.")]
    [CatalogGroup("read_jira")]
    public Task<string> GetJiraCurrentUser(string? cloudId = null, CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.GetAsync("rest/api/3/myself", cancellationToken);
    }

    [McpServerTool(Name = "getJiraUser", ReadOnly = true, Destructive = false)]
    [Description("Retrieve a user profile by account ID.")]
    [CatalogGroup("read_jira")]
    public Task<string> GetJiraUser(string accountId, string? cloudId = null, CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.GetAsync(AtlassianPaths.Q("rest/api/3/user", ("accountId", accountId)), cancellationToken);
    }

    [McpServerTool(Name = "listJiraStatuses", ReadOnly = true, Destructive = false)]
    [Description("List the possible work item statuses.")]
    [CatalogGroup("read_jira")]
    public Task<string> ListJiraStatuses(string? cloudId = null, CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.GetAsync("rest/api/3/status", cancellationToken);
    }

    [McpServerTool(Name = "listJiraProjectComponents", ReadOnly = true, Destructive = false)]
    [Description("List components with IDs, names, counts, and ownership.")]
    [CatalogGroup("read_jira")]
    public Task<string> ListJiraProjectComponents(string projectIdOrKey, string? cloudId = null, CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.GetAsync($"rest/api/3/project/{Uri.EscapeDataString(projectIdOrKey)}/components", cancellationToken);
    }

    [McpServerTool(Name = "getJiraProjectVersions", ReadOnly = true, Destructive = false)]
    [Description("Get a space's releases/versions, or a single version.")]
    [CatalogGroup("read_jira")]
    public Task<string> GetJiraProjectVersions(
        string? projectIdOrKey = null,
        string? versionId = null,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        var path = string.IsNullOrWhiteSpace(versionId)
            ? $"rest/api/3/project/{Uri.EscapeDataString(projectIdOrKey ?? "")}/versions"
            : $"rest/api/3/version/{Uri.EscapeDataString(versionId)}";
        return jira.GetAsync(path, cancellationToken);
    }

    [McpServerTool(Name = "getJiraProjectVersionRelatedWork", ReadOnly = true, Destructive = false)]
    [Description("Get related work links on a space version.")]
    [CatalogGroup("read_jira")]
    public Task<string> GetJiraProjectVersionRelatedWork(string versionId, string? cloudId = null, CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.GetAsync($"rest/api/3/version/{Uri.EscapeDataString(versionId)}/relatedwork", cancellationToken);
    }

    [McpServerTool(Name = "listJiraBoards", ReadOnly = true, Destructive = false)]
    [Description("List the boards visible to the current user.")]
    [CatalogGroup("read_jira")]
    public Task<string> ListJiraBoards(
        string? projectKey = null,
        string? name = null,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.GetAsync(AtlassianPaths.Q("rest/agile/1.0/board", ("projectKeyOrId", projectKey), ("name", name)), cancellationToken);
    }

    [McpServerTool(Name = "getJiraBoardConfig", ReadOnly = true, Destructive = false)]
    [Description("Get a board's configuration: filter, columns, and status mappings.")]
    [CatalogGroup("read_jira")]
    public Task<string> GetJiraBoardConfig(string boardId, string? cloudId = null, CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.GetAsync($"rest/agile/1.0/board/{Uri.EscapeDataString(boardId)}/configuration", cancellationToken);
    }

    [McpServerTool(Name = "getJiraBoardIssueData", ReadOnly = true, Destructive = false)]
    [Description("Get the work items on a board, with optional filtering.")]
    [CatalogGroup("read_jira")]
    public Task<string> GetJiraBoardIssueData(
        string boardId,
        string? jql = null,
        int? maxResults = null,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.GetAsync(
            AtlassianPaths.Q($"rest/agile/1.0/board/{Uri.EscapeDataString(boardId)}/issue", ("jql", jql), ("maxResults", maxResults?.ToString())),
            cancellationToken);
    }

    [McpServerTool(Name = "getJiraBoardSprintData", ReadOnly = true, Destructive = false)]
    [Description("Get board plus sprint data, defaulting to the active sprint.")]
    [CatalogGroup("read_jira")]
    public async Task<string> GetJiraBoardSprintData(string boardId, string? cloudId = null, CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        var board = await jira.SendAsync(HttpMethod.Get, $"rest/agile/1.0/board/{Uri.EscapeDataString(boardId)}", null, cancellationToken);
        if (!board.IsSuccess)
            return board.ForTool();
        var sprints = await jira.SendAsync(
            HttpMethod.Get,
            $"rest/agile/1.0/board/{Uri.EscapeDataString(boardId)}/sprint?state=active",
            null,
            cancellationToken);
        if (!sprints.IsSuccess)
            return sprints.ForTool();
        return new JsonObject
        {
            ["board"] = ParseOrRaw(board.Body),
            ["activeSprints"] = ParseOrRaw(sprints.Body)
        }.ToJsonString();
    }

    [McpServerTool(Name = "listJiraBoardSprints", ReadOnly = true, Destructive = false)]
    [Description("List sprints from a board, filtered to active, future, or closed.")]
    [CatalogGroup("read_jira")]
    public Task<string> ListJiraBoardSprints(
        string boardId,
        string? state = null,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.GetAsync(
            AtlassianPaths.Q($"rest/agile/1.0/board/{Uri.EscapeDataString(boardId)}/sprint", ("state", state)),
            cancellationToken);
    }

    [McpServerTool(Name = "listJiraFilters", ReadOnly = true, Destructive = false)]
    [Description("Search saved filters, with their IDs and JQL.")]
    [CatalogGroup("read_jira")]
    public Task<string> ListJiraFilters(string? filterName = null, string? cloudId = null, CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.GetAsync(AtlassianPaths.Q("rest/api/3/filter/search", ("filterName", filterName)), cancellationToken);
    }

    [McpServerTool(Name = "listJiraDashboards", ReadOnly = true, Destructive = false)]
    [Description("List the dashboards visible to the current user.")]
    [CatalogGroup("read_jira")]
    public Task<string> ListJiraDashboards(string? cloudId = null, CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.GetAsync("rest/api/3/dashboard", cancellationToken);
    }

    [McpServerTool(Name = "getJiraEntityProperty", ReadOnly = true, Destructive = false)]
    [Description("Read a key/value store property on a work item, comment, worklog, dashboard item, or user.")]
    [CatalogGroup("read_jira")]
    public Task<string> GetJiraEntityProperty(
        string entity,
        string id,
        string propertyKey,
        string? dashboardId = null,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        var path = EntityPropertyPath(entity, id, propertyKey, dashboardId);
        return path.StartsWith("rest/", StringComparison.Ordinal)
            ? jira.GetAsync(path, cancellationToken)
            : Task.FromResult(path);
    }

    [McpServerTool(Name = "downloadJiraIssueAttachment", ReadOnly = true, Destructive = false)]
    [Description("Get a short-lived download URL for an attachment, plus a local save command.")]
    [CatalogGroup("read_jira")]
    public async Task<string> DownloadJiraIssueAttachment(string attachmentId, string? cloudId = null, CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        var metadata = await jira.SendAsync(
            HttpMethod.Get,
            $"rest/api/3/attachment/{Uri.EscapeDataString(attachmentId)}",
            null,
            cancellationToken);
        if (!metadata.IsSuccess)
            return metadata.ForTool();

        var contentPath = $"rest/api/3/attachment/content/{Uri.EscapeDataString(attachmentId)}";
        var url = $"{jira.BaseUrl.TrimEnd('/')}/{contentPath}";
        return metadata.Body +
            "\n\ncontentUrl: " + url +
            "\nsaveCommand: curl -L --user \"$ATLASSIAN_ACCOUNT_EMAIL:$ATLASSIAN_API_TOKEN\" -o attachment " + url;
    }

    internal static string EntityPropertyPath(string entity, string id, string propertyKey, string? dashboardId)
    {
        var key = Uri.EscapeDataString(propertyKey);
        var encoded = Uri.EscapeDataString(id);
        return entity switch
        {
            "issue" => $"rest/api/3/issue/{encoded}/properties/{key}",
            "comment" => $"rest/api/3/comment/{encoded}/properties/{key}",
            "worklog" => $"rest/api/3/worklog/{encoded}/properties/{key}",
            "user" => AtlassianPaths.Q($"rest/api/3/user/properties/{key}", ("accountId", id)),
            "dashboardItem" when !string.IsNullOrWhiteSpace(dashboardId) =>
                $"rest/api/3/dashboard/{Uri.EscapeDataString(dashboardId)}/items/{encoded}/properties/{key}",
            "dashboardItem" => "dashboardId is required when entity is dashboardItem.",
            _ => "entity must be issue, comment, worklog, dashboardItem, or user."
        };
    }

    private static JsonNode ParseOrRaw(string json)
    {
        try
        {
            return JsonNode.Parse(json) ?? new JsonObject();
        }
        catch (System.Text.Json.JsonException)
        {
            return json;
        }
    }
}
