namespace GovCloud.AtlassianMcp.Tests;

public sealed class EnvFileTests
{
    [Fact]
    public void Parse_skips_blanks_and_comments_and_strips_matching_quotes()
    {
        const string text = """
            # Atlassian account

            ATLASSIAN_SITE_URL=https://example.atlassian-us-gov-mod.net
              ATLASSIAN_ACCOUNT_EMAIL = "person@example.com"
            ATLASSIAN_API_TOKEN='abc=123'
            QUOTE_MISMATCH="open'
            EMPTY=
            not a pair
            =no-key
            """;

        var pairs = EnvFile.Parse(text.Replace("\n", "\r\n"));

        Assert.Equal(
            [
                new("ATLASSIAN_SITE_URL", "https://example.atlassian-us-gov-mod.net"),
                new("ATLASSIAN_ACCOUNT_EMAIL", "person@example.com"),
                new("ATLASSIAN_API_TOKEN", "abc=123"),
                new("QUOTE_MISMATCH", "\"open'"),
                new KeyValuePair<string, string>("EMPTY", "")
            ],
            pairs);
    }

    [Fact]
    public void Load_fills_unset_variables_and_leaves_set_ones_alone()
    {
        var suffix = Guid.NewGuid().ToString("N");
        var fromFile = $"ENVFILE_TEST_FILE_{suffix}";
        var alreadySet = $"ENVFILE_TEST_SET_{suffix}";
        var path = Path.Combine(Path.GetTempPath(), $"envfile-{suffix}.env");
        File.WriteAllText(path, $"{fromFile}=from-file\n{alreadySet}=from-file\n");
        Environment.SetEnvironmentVariable(alreadySet, "from-environment");
        try
        {
            Assert.True(EnvFile.Load(path));

            Assert.Equal("from-file", Environment.GetEnvironmentVariable(fromFile));
            Assert.Equal("from-environment", Environment.GetEnvironmentVariable(alreadySet));
        }
        finally
        {
            Environment.SetEnvironmentVariable(fromFile, null);
            Environment.SetEnvironmentVariable(alreadySet, null);
            File.Delete(path);
        }
    }

    [Fact]
    public void Load_of_a_missing_file_returns_false()
    {
        Assert.False(EnvFile.Load(Path.Combine(Path.GetTempPath(), $"missing-{Guid.NewGuid():N}.env")));
    }
}
