using System.ComponentModel;
using ModelContextProtocol.Server;

namespace GovCloud.AtlassianMcp;

[McpServerToolType]
public sealed class JiraDeleteTools(AtlassianClient jira)
{
    [McpServerTool(Name = "deleteJiraIssue", ReadOnly = false, Destructive = true)]
    [Description("Permanently delete a work item. This can't be undone.")]
    [CatalogGroup("delete_jira")]
    public Task<string> DeleteJiraIssue(string issueIdOrKey, string? cloudId = null, CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.SendJsonAsync(HttpMethod.Delete, AtlassianPaths.Issue(issueIdOrKey), null, cancellationToken);
    }

    [McpServerTool(Name = "deleteJiraComment", ReadOnly = false, Destructive = true)]
    [Description("Permanently delete a comment from a work item. This can't be undone.")]
    [CatalogGroup("delete_jira")]
    public Task<string> DeleteJiraComment(
        string issueIdOrKey,
        string commentId,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.SendJsonAsync(
            HttpMethod.Delete,
            $"{AtlassianPaths.Issue(issueIdOrKey)}/comment/{Uri.EscapeDataString(commentId)}",
            null,
            cancellationToken);
    }

    [McpServerTool(Name = "deleteJiraIssueAttachment", ReadOnly = false, Destructive = true)]
    [Description("Permanently delete an attachment from a work item. This can't be undone.")]
    [CatalogGroup("delete_jira")]
    public Task<string> DeleteJiraIssueAttachment(string attachmentId, string? cloudId = null, CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.SendJsonAsync(
            HttpMethod.Delete,
            $"rest/api/3/attachment/{Uri.EscapeDataString(attachmentId)}",
            null,
            cancellationToken);
    }
}
