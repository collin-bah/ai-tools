using System.ComponentModel;
using System.Text.Json.Nodes;
using ModelContextProtocol.Server;

namespace GovCloud.AtlassianMcp;

[McpServerToolType]
public sealed class ConfluenceTools(AtlassianClient jira)
{
    [McpServerTool(Name = "searchConfluence", ReadOnly = true, Destructive = false)]
    [Description("Search Confluence content with CQL.")]
    [CatalogGroup("search_confluence")]
    public Task<string> SearchConfluence(
        string cql,
        int? limit = null,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.GetAsync(AtlassianPaths.Q("wiki/rest/api/search", ("cql", cql), ("limit", limit?.ToString())), cancellationToken);
    }

    [McpServerTool(Name = "getConfluenceContent", ReadOnly = true, Destructive = false)]
    [Description("Read any Confluence content: page, blog, live doc, comment, whiteboard, embed, database, or folder.")]
    [CatalogGroup("read_confluence")]
    public Task<string> GetConfluenceContent(
        string contentId,
        string contentType = "page",
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        var collection = Collection(contentType);
        if (collection is null)
            return Task.FromResult("contentType must be page, blog, comment, whiteboard, embed, database, or folder.");
        return jira.GetAsync(
            AtlassianPaths.Q($"wiki/api/v2/{collection}/{Uri.EscapeDataString(contentId)}", ("body-format", "storage")),
            cancellationToken);
    }

    [McpServerTool(Name = "listConfluenceContent", ReadOnly = true, Destructive = false)]
    [Description("List content of one type within a single space.")]
    [CatalogGroup("read_confluence")]
    public Task<string> ListConfluenceContent(
        string spaceId,
        string contentType = "page",
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        var collection = Collection(contentType);
        if (collection is null)
            return Task.FromResult("contentType must be page, blog, comment, whiteboard, embed, database, or folder.");
        return jira.GetAsync(AtlassianPaths.Q($"wiki/api/v2/{collection}", ("space-id", spaceId)), cancellationToken);
    }

    [McpServerTool(Name = "listConfluenceSpaces", ReadOnly = true, Destructive = false)]
    [Description("List accessible spaces.")]
    [CatalogGroup("read_confluence")]
    public Task<string> ListConfluenceSpaces(string? cloudId = null, CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        return jira.GetAsync("wiki/api/v2/spaces", cancellationToken);
    }

    [McpServerTool(Name = "getConfluenceSpace", ReadOnly = true, Destructive = false)]
    [Description("Retrieve a space by ID or key, with its enabled types and instructions.")]
    [CatalogGroup("read_confluence")]
    public Task<string> GetConfluenceSpace(string idOrKey, string? cloudId = null, CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        var path = long.TryParse(idOrKey, out _)
            ? $"wiki/api/v2/spaces/{Uri.EscapeDataString(idOrKey)}"
            : AtlassianPaths.Q("wiki/api/v2/spaces", ("keys", idOrKey));
        return jira.GetAsync(path, cancellationToken);
    }

    [McpServerTool(Name = "createConfluenceContent", ReadOnly = false, Destructive = false)]
    [Description("Create a page, blog post, live doc, whiteboard, database, embed, smart link, or folder.")]
    [CatalogGroup("write_confluence")]
    public Task<string> CreateConfluenceContent(
        string spaceId,
        string title,
        string body,
        string contentType = "page",
        string? parentId = null,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        var collection = Collection(contentType);
        if (collection is null)
            return Task.FromResult("contentType must be page, blog, comment, whiteboard, embed, database, or folder.");
        var payload = new JsonObject
        {
            ["spaceId"] = spaceId,
            ["status"] = "current",
            ["title"] = title,
            ["body"] = new JsonObject { ["representation"] = "storage", ["value"] = body }
        };
        if (!string.IsNullOrWhiteSpace(parentId))
            payload["parentId"] = parentId;
        return jira.SendJsonAsync(HttpMethod.Post, $"wiki/api/v2/{collection}", payload.ToJsonString(), cancellationToken);
    }

    [McpServerTool(Name = "updateConfluenceContent", ReadOnly = false, Destructive = false)]
    [Description("Update docs, whiteboards, or databases via replacement or granular edits.")]
    [CatalogGroup("write_confluence")]
    public Task<string> UpdateConfluenceContent(
        string contentId,
        string title,
        int version,
        string body,
        string contentType = "page",
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        var collection = Collection(contentType);
        if (collection is null)
            return Task.FromResult("contentType must be page, blog, comment, whiteboard, embed, database, or folder.");
        var payload = new JsonObject
        {
            ["id"] = contentId,
            ["status"] = "current",
            ["title"] = title,
            ["body"] = new JsonObject { ["representation"] = "storage", ["value"] = body },
            ["version"] = new JsonObject { ["number"] = version }
        }.ToJsonString();
        return jira.SendJsonAsync(HttpMethod.Put, $"wiki/api/v2/{collection}/{Uri.EscapeDataString(contentId)}", payload, cancellationToken);
    }

    [McpServerTool(Name = "listConfluenceComments", ReadOnly = true, Destructive = false)]
    [Description("List the comments on a page or blog post.")]
    [CatalogGroup("read_confluence")]
    public Task<string> ListConfluenceComments(
        string contentId,
        string contentType = "page",
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        var collection = contentType == "blog" ? "blogposts" : "pages";
        return jira.GetAsync($"wiki/api/v2/{collection}/{Uri.EscapeDataString(contentId)}/footer-comments", cancellationToken);
    }

    [McpServerTool(Name = "getConfluenceComment", ReadOnly = true, Destructive = false)]
    [Description("Get a single comment by ID.")]
    [CatalogGroup("read_confluence")]
    public Task<string> GetConfluenceComment(
        string commentId,
        string commentType = "footer",
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        var collection = commentType == "inline" ? "inline-comments" : "footer-comments";
        return jira.GetAsync(
            AtlassianPaths.Q($"wiki/api/v2/{collection}/{Uri.EscapeDataString(commentId)}", ("body-format", "storage")),
            cancellationToken);
    }

    [McpServerTool(Name = "createConfluenceComment", ReadOnly = false, Destructive = false)]
    [Description("Create or reply to a footer or inline comment.")]
    [CatalogGroup("write_confluence")]
    public Task<string> CreateConfluenceComment(
        string body,
        string? pageId = null,
        string? blogPostId = null,
        string? parentCommentId = null,
        string? cloudId = null,
        CancellationToken cancellationToken = default)
    {
        _ = cloudId;
        var payload = new JsonObject
        {
            ["body"] = new JsonObject { ["representation"] = "storage", ["value"] = body }
        };
        if (!string.IsNullOrWhiteSpace(pageId))
            payload["pageId"] = pageId;
        if (!string.IsNullOrWhiteSpace(blogPostId))
            payload["blogPostId"] = blogPostId;
        if (!string.IsNullOrWhiteSpace(parentCommentId))
            payload["parentCommentId"] = parentCommentId;
        return jira.SendJsonAsync(HttpMethod.Post, "wiki/api/v2/footer-comments", payload.ToJsonString(), cancellationToken);
    }

    private static string? Collection(string contentType) => contentType switch
    {
        "page" or "live doc" or "livedoc" => "pages",
        "blog" or "blogpost" => "blogposts",
        "comment" => "footer-comments",
        "whiteboard" => "whiteboards",
        "embed" or "smart link" or "smartlink" => "embeds",
        "database" => "databases",
        "folder" => "folders",
        _ => null
    };
}
