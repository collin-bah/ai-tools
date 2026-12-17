namespace GovCloud.AtlassianMcp.Tests;

public sealed class ToolCatalogTests
{
    public static readonly string[] DeleteTools = ["deleteJiraIssue", "deleteJiraComment", "deleteJiraIssueAttachment"];

    public static readonly string[] Expected =
    [
        "getJiraIssue",
        "listJiraProjects",
        "listJiraProjectIssueTypesMetadata",
        "getJiraIssueTypeMetaWithFields",
        "listJiraIssueTransitions",
        "listJiraIssueLinkTypes",
        "listJiraIssueRemoteIssueLinks",
        "listJiraIssueWorklogs",
        "lookupJiraAccountId",
        "listJiraIssueAssignableUsers",
        "listJiraIssueComments",
        "listJiraIssueChangelogs",
        "getJiraCurrentUser",
        "getJiraUser",
        "listJiraStatuses",
        "listJiraProjectComponents",
        "getJiraProjectVersions",
        "getJiraProjectVersionRelatedWork",
        "listJiraBoards",
        "getJiraBoardConfig",
        "getJiraBoardIssueData",
        "getJiraBoardSprintData",
        "listJiraBoardSprints",
        "listJiraFilters",
        "listJiraDashboards",
        "getJiraEntityProperty",
        "downloadJiraIssueAttachment",
        "createJiraIssue",
        "editJiraIssue",
        "transitionJiraIssue",
        "addOrEditJiraIssueComment",
        "addOrEditJiraIssueWorklog",
        "createJiraIssueLink",
        "manageJiraProjectVersion",
        "manageJiraProjectVersionRelatedWork",
        "manageJiraSprint",
        "createJiraBoard",
        "watchJiraIssue",
        "uploadAttachmentToJiraIssue",
        "editJiraEntityProperty",
        "createJiraIssueRemoteIssueLink",
        "convertJiraIssueHierarchy",
        "searchJiraIssuesUsingJql",
        "searchConfluence",
        "getConfluenceContent",
        "listConfluenceContent",
        "listConfluenceSpaces",
        "getConfluenceSpace",
        "createConfluenceContent",
        "updateConfluenceContent",
        "listConfluenceComments",
        "getConfluenceComment",
        "createConfluenceComment"
    ];

    [Fact]
    public void The_catalog_matches_the_registered_tool_names()
    {
        var tools = ToolCatalog.List(Config(allowDelete: "true"));

        Assert.Equal(
            Expected.Concat(DeleteTools).OrderBy(name => name, StringComparer.Ordinal),
            tools.Select(tool => tool.Name).OrderBy(name => name, StringComparer.Ordinal));
        Assert.All(tools, tool => Assert.False(string.IsNullOrWhiteSpace(tool.Description)));
        Assert.All(tools, tool => Assert.False(string.IsNullOrWhiteSpace(tool.Group)));
        Assert.Equal("Get a work item by ID or key.", tools.Single(tool => tool.Name == "getJiraIssue").Description);
        Assert.True(tools.Single(tool => tool.Name == "getJiraIssue").ReadOnly);
        Assert.False(tools.Single(tool => tool.Name == "getJiraIssue").Destructive);
        Assert.False(tools.Single(tool => tool.Name == "createJiraIssue").Destructive);
        Assert.True(tools.Single(tool => tool.Name == "deleteJiraIssue").Destructive);
        Assert.Equal("search_confluence", tools.Single(tool => tool.Name == "searchConfluence").Group);
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("false")]
    [InlineData("1")]
    [InlineData("yes")]
    public void Delete_tools_are_hidden_unless_allow_delete_is_true(string? allowDelete)
    {
        var names = ToolCatalog.List(Config(allowDelete)).Select(tool => tool.Name).ToList();

        Assert.Equal(Expected.OrderBy(name => name, StringComparer.Ordinal), names.OrderBy(name => name, StringComparer.Ordinal));
    }

    [Theory]
    [InlineData("true")]
    [InlineData(" TRUE ")]
    public void Allow_delete_true_adds_the_delete_tools(string allowDelete)
    {
        var names = ToolCatalog.List(Config(allowDelete)).Select(tool => tool.Name).ToList();

        Assert.All(DeleteTools, name => Assert.Contains(name, names));
    }

    private static SiteConfig Config(string? allowDelete) => SiteConfig.From(
        "https://example.atlassian-us-gov-mod.net",
        "person@example.com",
        "token",
        null,
        null,
        null,
        allowDelete);
}
