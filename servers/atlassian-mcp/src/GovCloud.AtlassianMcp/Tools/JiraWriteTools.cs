using System.ComponentModel;
using System.Text.Json.Nodes;
using ModelContextProtocol.Server;

namespace GovCloud.AtlassianMcp;

[McpServerToolType]
public sealed class JiraWriteTools(AtlassianClient jira)
{
    [McpServerTool(Name = "createJiraIssue", ReadOnly = false, Destructive = false)]
    [Description("Create a new work item.")]
    [CatalogGroup("write_jira")]
    public Task<string> CreateJiraIssue(
        string projectKey,
        string issueType,
        string summary,
        string? description = null,
        string? parentKey = null,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        var fields = new JsonObject
        {
            ["project"] = new JsonObject { ["key"] = projectKey },
            ["issuetype"] = new JsonObject { ["name"] = issueType },
            ["summary"] = summary
        };
        if (!string.IsNullOrWhiteSpace(description))
            fields["description"] = Adf(description);
        if (!string.IsNullOrWhiteSpace(parentKey))
            fields["parent"] = new JsonObject { ["key"] = parentKey };
        var body = new JsonObject { ["fields"] = fields }.ToJsonString();
        return jira.SendJsonAsync(HttpMethod.Post, "rest/api/3/issue", body, cancellationToken);
    }

    [McpServerTool(Name = "editJiraIssue", ReadOnly = false, Destructive = false)]
    [Description("Edit an existing work item's editable fields.")]
    [CatalogGroup("write_jira")]
    public Task<string> EditJiraIssue(
        string issueIdOrKey,
        string fieldsJson,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        JsonObject? fields;
        try
        {
            fields = JsonNode.Parse(fieldsJson) as JsonObject;
        }
        catch (System.Text.Json.JsonException)
        {
            fields = null;
        }

        if (fields is null)
            return Task.FromResult("fieldsJson must be a JSON object of Jira fields.");
        var body = new JsonObject { ["fields"] = fields }.ToJsonString();
        return jira.SendJsonAsync(HttpMethod.Put, AtlassianPaths.Issue(issueIdOrKey), body, cancellationToken);
    }

    [McpServerTool(Name = "transitionJiraIssue", ReadOnly = false, Destructive = false)]
    [Description("Transition a work item to a new status, or assign it to a sprint or the backlog.")]
    [CatalogGroup("write_jira")]
    public Task<string> TransitionJiraIssue(
        string issueIdOrKey,
        string? transitionId = null,
        string? sprintId = null,
        bool toBacklog = false,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        var chosen = (transitionId is not null ? 1 : 0) + (sprintId is not null ? 1 : 0) + (toBacklog ? 1 : 0);
        if (chosen != 1)
            return Task.FromResult("Pass exactly one of transitionId, sprintId, or toBacklog.");

        if (transitionId is not null)
        {
            var body = new JsonObject { ["transition"] = new JsonObject { ["id"] = transitionId } }.ToJsonString();
            return jira.SendJsonAsync(HttpMethod.Post, $"{AtlassianPaths.Issue(issueIdOrKey)}/transitions", body, cancellationToken);
        }

        var issues = new JsonObject { ["issues"] = new JsonArray { issueIdOrKey } }.ToJsonString();
        if (sprintId is not null)
            return jira.SendJsonAsync(HttpMethod.Post, $"rest/agile/1.0/sprint/{Uri.EscapeDataString(sprintId)}/issue", issues, cancellationToken);
        return jira.SendJsonAsync(HttpMethod.Post, "rest/agile/1.0/backlog/issue", issues, cancellationToken);
    }

    [McpServerTool(Name = "addOrEditJiraIssueComment", ReadOnly = false, Destructive = false)]
    [Description("Add a comment, or edit an existing one.")]
    [CatalogGroup("write_jira")]
    public Task<string> AddOrEditJiraIssueComment(
        string issueIdOrKey,
        string comment,
        string? commentId = null,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        var body = new JsonObject { ["body"] = Adf(comment) }.ToJsonString();
        if (string.IsNullOrWhiteSpace(commentId))
            return jira.SendJsonAsync(HttpMethod.Post, $"{AtlassianPaths.Issue(issueIdOrKey)}/comment", body, cancellationToken);
        return jira.SendJsonAsync(
            HttpMethod.Put,
            $"{AtlassianPaths.Issue(issueIdOrKey)}/comment/{Uri.EscapeDataString(commentId)}",
            body,
            cancellationToken);
    }

    [McpServerTool(Name = "addOrEditJiraIssueWorklog", ReadOnly = false, Destructive = false)]
    [Description("Log time, or edit an existing worklog.")]
    [CatalogGroup("write_jira")]
    public Task<string> AddOrEditJiraIssueWorklog(
        string issueIdOrKey,
        string timeSpent,
        string? comment = null,
        string? worklogId = null,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        var payload = new JsonObject { ["timeSpent"] = timeSpent };
        if (!string.IsNullOrWhiteSpace(comment))
            payload["comment"] = Adf(comment);
        var body = payload.ToJsonString();
        if (string.IsNullOrWhiteSpace(worklogId))
            return jira.SendJsonAsync(HttpMethod.Post, $"{AtlassianPaths.Issue(issueIdOrKey)}/worklog", body, cancellationToken);
        return jira.SendJsonAsync(
            HttpMethod.Put,
            $"{AtlassianPaths.Issue(issueIdOrKey)}/worklog/{Uri.EscapeDataString(worklogId)}",
            body,
            cancellationToken);
    }

    [McpServerTool(Name = "createJiraIssueLink", ReadOnly = false, Destructive = false)]
    [Description("Create a link between two work items.")]
    [CatalogGroup("write_jira")]
    public Task<string> CreateJiraIssueLink(
        string linkType,
        string inwardIssueKey,
        string outwardIssueKey,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        var body = new JsonObject
        {
            ["type"] = new JsonObject { ["name"] = linkType },
            ["inwardIssue"] = new JsonObject { ["key"] = inwardIssueKey },
            ["outwardIssue"] = new JsonObject { ["key"] = outwardIssueKey }
        }.ToJsonString();
        return jira.SendJsonAsync(HttpMethod.Post, "rest/api/3/issueLink", body, cancellationToken);
    }

    [McpServerTool(Name = "manageJiraProjectVersion", ReadOnly = false, Destructive = false)]
    [Description("Create, update, release, or archive a space version.")]
    [CatalogGroup("write_jira")]
    public Task<string> ManageJiraProjectVersion(
        [Description("create, update, release, or archive")] string action,
        string? name = null,
        string? projectKey = null,
        string? versionId = null,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        switch (action)
        {
            case "create":
                var created = new JsonObject { ["name"] = name, ["project"] = projectKey }.ToJsonString();
                return jira.SendJsonAsync(HttpMethod.Post, "rest/api/3/version", created, cancellationToken);
            case "update":
                return jira.SendJsonAsync(HttpMethod.Put, VersionPath(versionId), new JsonObject { ["name"] = name }.ToJsonString(), cancellationToken);
            case "release":
                return jira.SendJsonAsync(HttpMethod.Put, VersionPath(versionId), new JsonObject { ["released"] = true }.ToJsonString(), cancellationToken);
            case "archive":
                return jira.SendJsonAsync(HttpMethod.Put, VersionPath(versionId), new JsonObject { ["archived"] = true }.ToJsonString(), cancellationToken);
            default:
                return Task.FromResult("action must be create, update, release, or archive.");
        }
    }

    [McpServerTool(Name = "manageJiraProjectVersionRelatedWork", ReadOnly = false, Destructive = false)]
    [Description("Create or update related work links on a space version.")]
    [CatalogGroup("write_jira")]
    public Task<string> ManageJiraProjectVersionRelatedWork(
        [Description("create or update")] string action,
        string versionId,
        string? relatedWorkId = null,
        string? category = null,
        string? title = null,
        string? url = null,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        var payload = new JsonObject();
        if (category is not null) payload["category"] = category;
        if (title is not null) payload["title"] = title;
        if (url is not null) payload["url"] = url;
        var body = payload.ToJsonString();
        var root = $"rest/api/3/version/{Uri.EscapeDataString(versionId)}/relatedwork";
        if (action == "create")
            return jira.SendJsonAsync(HttpMethod.Post, root, body, cancellationToken);
        if (action == "update")
            return jira.SendJsonAsync(HttpMethod.Put, $"{root}/{Uri.EscapeDataString(relatedWorkId ?? "")}", body, cancellationToken);
        return Task.FromResult("action must be create or update.");
    }

    [McpServerTool(Name = "manageJiraSprint", ReadOnly = false, Destructive = false)]
    [Description("Create, populate, start, update, or close a sprint.")]
    [CatalogGroup("write_jira")]
    public Task<string> ManageJiraSprint(
        [Description("create, populate, start, update, or close")] string action,
        string? sprintId = null,
        string? name = null,
        string? originBoardId = null,
        string? startDate = null,
        string? endDate = null,
        string? issueKeys = null,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        switch (action)
        {
            case "create":
                var created = new JsonObject { ["name"] = name, ["originBoardId"] = ParseId(originBoardId) };
                if (startDate is not null) created["startDate"] = startDate;
                if (endDate is not null) created["endDate"] = endDate;
                return jira.SendJsonAsync(HttpMethod.Post, "rest/agile/1.0/sprint", created.ToJsonString(), cancellationToken);
            case "update":
                return jira.SendJsonAsync(HttpMethod.Put, SprintPath(sprintId), SprintFields(name, startDate, endDate, null), cancellationToken);
            case "start":
                return jira.SendJsonAsync(HttpMethod.Put, SprintPath(sprintId), SprintFields(name, startDate, endDate, "active"), cancellationToken);
            case "close":
                return jira.SendJsonAsync(HttpMethod.Put, SprintPath(sprintId), new JsonObject { ["state"] = "closed" }.ToJsonString(), cancellationToken);
            case "populate":
                var issues = new JsonArray();
                foreach (var key in (issueKeys ?? "").Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
                    issues.Add(key);
                var body = new JsonObject { ["issues"] = issues }.ToJsonString();
                return jira.SendJsonAsync(HttpMethod.Post, $"{SprintPath(sprintId)}/issue", body, cancellationToken);
            default:
                return Task.FromResult("action must be create, populate, start, update, or close.");
        }
    }

    [McpServerTool(Name = "createJiraBoard", ReadOnly = false, Destructive = false)]
    [Description("Create a company-managed scrum or kanban board from a filter.")]
    [CatalogGroup("write_jira")]
    public Task<string> CreateJiraBoard(
        string name,
        string type,
        string filterId,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        var body = new JsonObject
        {
            ["name"] = name,
            ["type"] = type,
            ["filterId"] = ParseId(filterId)
        }.ToJsonString();
        return jira.SendJsonAsync(HttpMethod.Post, "rest/agile/1.0/board", body, cancellationToken);
    }

    [McpServerTool(Name = "watchJiraIssue", ReadOnly = false, Destructive = false)]
    [Description("Watch or unwatch a work item.")]
    [CatalogGroup("write_jira")]
    public Task<string> WatchJiraIssue(
        string issueIdOrKey,
        bool watch,
        string? accountId = null,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        var path = $"{AtlassianPaths.Issue(issueIdOrKey)}/watchers";
        if (watch)
        {
            var body = accountId is null ? null : System.Text.Json.JsonSerializer.Serialize(accountId);
            return jira.SendJsonAsync(HttpMethod.Post, path, body, cancellationToken);
        }

        var deletePath = AtlassianPaths.Q(path, ("accountId", accountId));
        return jira.SendJsonAsync(HttpMethod.Delete, deletePath, null, cancellationToken);
    }

    [McpServerTool(Name = "uploadAttachmentToJiraIssue", ReadOnly = false, Destructive = false)]
    [Description("Attach a local file to a work item.")]
    [CatalogGroup("write_jira")]
    public Task<string> UploadAttachmentToJiraIssue(
        string issueIdOrKey,
        string filePath,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.UploadAsync(issueIdOrKey, filePath, cancellationToken);
    }

    [McpServerTool(Name = "editJiraEntityProperty", ReadOnly = false, Destructive = false)]
    [Description("Set a key/value store property on a work item, comment, worklog, dashboard item, or user.")]
    [CatalogGroup("write_jira")]
    public Task<string> EditJiraEntityProperty(
        string entity,
        string id,
        string propertyKey,
        string valueJson,
        string? dashboardId = null,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        var path = JiraReadTools.EntityPropertyPath(entity, id, propertyKey, dashboardId);
        if (!path.StartsWith("rest/", StringComparison.Ordinal))
            return Task.FromResult(path);
        try
        {
            if (JsonNode.Parse(valueJson) is null && valueJson != "null")
                return Task.FromResult("valueJson must be JSON.");
        }
        catch (System.Text.Json.JsonException)
        {
            return Task.FromResult("valueJson must be JSON.");
        }
        return jira.SendJsonAsync(HttpMethod.Put, path, valueJson, cancellationToken);
    }

    [McpServerTool(Name = "createJiraIssueRemoteIssueLink", ReadOnly = false, Destructive = false)]
    [Description("Create a web link on a work item for a Confluence page or external URL.")]
    [CatalogGroup("write_jira")]
    public Task<string> CreateJiraIssueRemoteIssueLink(
        string issueIdOrKey,
        string url,
        string title,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        var body = new JsonObject
        {
            ["object"] = new JsonObject { ["url"] = url, ["title"] = title }
        }.ToJsonString();
        return jira.SendJsonAsync(HttpMethod.Post, $"{AtlassianPaths.Issue(issueIdOrKey)}/remotelink", body, cancellationToken);
    }

    [McpServerTool(Name = "convertJiraIssueHierarchy", ReadOnly = false, Destructive = false)]
    [Description("Convert a work item into a sub-task under a parent, or a sub-task back into a standard work item, with preview steps before the change is made.")]
    [CatalogGroup("write_jira")]
    public Task<string> ConvertJiraIssueHierarchy(
        string issueIdOrKey,
        string? parentKey = null,
        string? issueType = null,
        bool commit = false,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        if (!commit)
        {
            return Task.FromResult(new JsonObject
            {
                ["preview"] = true,
                ["issueIdOrKey"] = issueIdOrKey,
                ["parentKey"] = parentKey,
                ["issueType"] = issueType,
                ["next"] = "Call again with commit true to apply this change."
            }.ToJsonString());
        }

        var fields = new JsonObject();
        if (!string.IsNullOrWhiteSpace(parentKey))
            fields["parent"] = new JsonObject { ["key"] = parentKey };
        if (!string.IsNullOrWhiteSpace(issueType))
            fields["issuetype"] = new JsonObject { ["name"] = issueType };
        var body = new JsonObject { ["fields"] = fields }.ToJsonString();
        return jira.SendJsonAsync(HttpMethod.Put, AtlassianPaths.Issue(issueIdOrKey), body, cancellationToken);
    }

    private static JsonObject Adf(string text) => new()
    {
        ["type"] = "doc",
        ["version"] = 1,
        ["content"] = new JsonArray
        {
            new JsonObject
            {
                ["type"] = "paragraph",
                ["content"] = new JsonArray
                {
                    new JsonObject { ["type"] = "text", ["text"] = text }
                }
            }
        }
    };

    private static string VersionPath(string? versionId) => $"rest/api/3/version/{Uri.EscapeDataString(versionId ?? "")}";

    private static string SprintPath(string? sprintId) => $"rest/agile/1.0/sprint/{Uri.EscapeDataString(sprintId ?? "")}";

    private static string SprintFields(string? name, string? startDate, string? endDate, string? state)
    {
        var payload = new JsonObject();
        if (name is not null) payload["name"] = name;
        if (startDate is not null) payload["startDate"] = startDate;
        if (endDate is not null) payload["endDate"] = endDate;
        if (state is not null) payload["state"] = state;
        return payload.ToJsonString();
    }

    private static JsonNode? ParseId(string? value) =>
        int.TryParse(value, out var number) ? JsonValue.Create(number) : JsonValue.Create(value);
}
