using System.ComponentModel;
using System.Reflection;
using ModelContextProtocol.Protocol;
using ModelContextProtocol.Server;

namespace GovCloud.AtlassianMcp;

[AttributeUsage(AttributeTargets.Method)]
public sealed class CatalogGroupAttribute(string group) : Attribute
{
    public string Group { get; } = group;
}

public sealed record ToolInfo(string Name, string Description, string Group, bool Destructive, bool ReadOnly);

public static class ToolCatalog
{
    public static IReadOnlyList<Type> Types(SiteConfig config) =>
        typeof(ToolCatalog).Assembly
            .GetTypes()
            .Where(type => type.GetCustomAttribute<McpServerToolTypeAttribute>() is not null)
            .Where(type => config.AllowDelete || type != typeof(JiraDeleteTools))
            .ToList();

    public static IReadOnlyList<ToolInfo> List(SiteConfig config)
    {
        return Types(config)
            .SelectMany(type => type.GetMethods(BindingFlags.Instance | BindingFlags.Public | BindingFlags.DeclaredOnly))
            .Select(method => (Method: method, Tool: method.GetCustomAttribute<McpServerToolAttribute>()))
            .Where(pair => pair.Tool is not null)
            .Select(pair => new ToolInfo(
                pair.Tool!.Name ?? pair.Method.Name,
                pair.Method.GetCustomAttribute<DescriptionAttribute>()?.Description ?? "",
                pair.Method.GetCustomAttribute<CatalogGroupAttribute>()?.Group ?? "",
                pair.Tool.Destructive,
                pair.Tool.ReadOnly))
            .OrderBy(tool => tool.Group, StringComparer.Ordinal)
            .ThenBy(tool => tool.Name, StringComparer.Ordinal)
            .ToList();
    }

    public static IMcpServerBuilder WithAtlassianTools(this IMcpServerBuilder builder, SiteConfig config) =>
        builder
            .WithTools(toolTypes: Types(config))
            .WithRequestFilters(filters => filters.AddCallToolFilter(next => (request, cancellationToken) =>
                config.IsReady
                    ? next(request, cancellationToken)
                    : ValueTask.FromResult(NotConfigured(config))));

    private static CallToolResult NotConfigured(SiteConfig config) => new()
    {
        IsError = true,
        Content =
        [
            new TextContentBlock
            {
                Text = $"The Atlassian connection is not configured. {config.NotReadyReason} " +
                    "Fix the env file this server was started with, then restart the MCP server."
            }
        ]
    };
}
