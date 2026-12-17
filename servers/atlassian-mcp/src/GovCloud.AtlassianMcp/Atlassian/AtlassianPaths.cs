namespace GovCloud.AtlassianMcp;

public static class AtlassianPaths
{
    public static string Q(string path, params (string Key, string? Value)[] query)
    {
        var pairs = query
            .Where(item => !string.IsNullOrWhiteSpace(item.Value))
            .Select(item => $"{Uri.EscapeDataString(item.Key)}={Uri.EscapeDataString(item.Value!)}");
        var text = string.Join("&", pairs);
        return text.Length == 0 ? path : $"{path}?{text}";
    }

    public static string Issue(string key) => $"rest/api/3/issue/{Uri.EscapeDataString(key)}";
}
