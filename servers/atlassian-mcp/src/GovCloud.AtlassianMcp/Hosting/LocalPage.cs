using System.Net;
using System.Text;

namespace GovCloud.AtlassianMcp;

public static class LocalPage
{
    private static readonly string[] GroupOrder =
    [
        "read_jira",
        "write_jira",
        "search_jira",
        "delete_jira",
        "read_confluence",
        "write_confluence",
        "search_confluence"
    ];

    public static string Render(PageModel page)
    {
        var tools = new StringBuilder();
        foreach (var group in GroupOrder)
        {
            var items = page.Tools.Where(tool => tool.Group == group).ToList();
            if (items.Count == 0)
                continue;
            tools.Append("<details class=\"card\" name=\"tools\"><summary><span class=\"name\">")
                .Append(E(group))
                .Append("</span><span class=\"meta\"><span class=\"count\">")
                .Append(items.Count)
                .Append(items.Count == 1 ? " tool" : " tools")
                .Append("</span><span class=\"chevron\" aria-hidden=\"true\"></span></span></summary><ul>");
            foreach (var tool in items)
            {
                var destructive = tool.Destructive ? " class=\"destructive\"" : "";
                var badge = tool.Destructive ? "<span class=\"badge\">Destructive</span> " : "";
                tools.Append("<li").Append(destructive).Append("><code>")
                    .Append(E(tool.Name)).Append("</code> ")
                    .Append(badge)
                    .Append(E(tool.Description))
                    .Append("</li>");
            }
            tools.Append("</ul></details>");
        }

        var banner = page.Sentence.Length == 0
            ? ""
            : "<p class=\"warning\" role=\"alert\"><svg viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.75\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M12 3.5 2.5 20.5h19L12 3.5z\"/><path d=\"M12 9.5v5\"/><path d=\"M12 17.2h.01\"/></svg><span>" + E(page.Sentence) + "</span></p>";

        return $$"""
            <!DOCTYPE html>
            <html lang="en">
            <head>
              <meta charset="utf-8">
              <title>GovCloud Atlassian MCP</title>
              <style>
                :root { color-scheme: light dark; --bg: #fff; --fg: #111827; --muted: #4b5563; --card: #f9fafb; --line: #e5e7eb; }
                @media (prefers-color-scheme: dark) {
                  :root { --bg: #030712; --fg: #fff; --muted: #9ca3af; --card: rgba(255,255,255,.05); --line: rgba(255,255,255,.1); }
                }
                * { box-sizing: border-box; }
                body { margin: 0; font-family: Inter, ui-sans-serif, system-ui, sans-serif; background: var(--bg); color: var(--fg); line-height: 1.5; }
                main { max-width: 46rem; margin: 0 auto; padding: 3rem 1.25rem 4rem; }
                h1 { font-size: 1.15rem; font-weight: 650; letter-spacing: -0.01em; margin: 1rem 0 0.75rem; }
                main > h1:first-of-type { margin-top: 0; }
                .card { background: var(--card); border: 1px solid var(--line); border-radius: 1rem; padding: 1.35rem 1.5rem 1.15rem; margin: 0 0 0.75rem; }
                .machine { margin: 0; font-size: 1.35rem; font-weight: 650; letter-spacing: -0.02em; }
                #state { display: flex; align-items: center; gap: 0.45rem; margin: 0.35rem 0 0; font-size: 0.78rem; font-weight: 700; letter-spacing: 0.08em; text-transform: uppercase; }
                #state::before { content: ""; width: 0.5rem; height: 0.5rem; border-radius: 50%; background: currentColor; box-shadow: 0 0 8px currentColor; flex: none; }
                .running #state { color: #3ddc97; }
                .stopped #state { color: #f07178; }
                .warning { display: flex; align-items: flex-start; gap: 0.65rem; margin: 0 0 1.25rem; padding: 0.75rem 1rem; border-radius: 0.75rem; background: rgba(245, 158, 11, .12); border: 1px solid rgba(245, 158, 11, .45); color: #b45309; }
                .warning svg { width: 1.15rem; height: 1.15rem; flex: none; margin-top: 0.12rem; }
                @media (prefers-color-scheme: dark) { .warning { color: #fbbf24; } }
                details.card { padding: 0; }
                details.card summary { list-style: none; cursor: pointer; display: flex; align-items: center; gap: 1rem; padding: 1.15rem 1.35rem 1.15rem 1.75rem; font-size: 1rem; font-weight: 650; }
                details.card summary::-webkit-details-marker { display: none; }
                .meta { margin-left: auto; display: flex; align-items: center; gap: 0.7rem; flex: none; }
                .chevron { width: 0.45rem; height: 0.45rem; border-right: 2px solid currentColor; border-bottom: 2px solid currentColor; transform: rotate(45deg) translateY(-1px); flex: none; }
                details.card[open] .chevron { transform: rotate(-135deg) translateY(-1px); }
                details.card ul { padding: 0 1.75rem 1.15rem 2.85rem; }
                .count { color: var(--muted); font-size: 0.85rem; font-weight: 600; font-variant-numeric: tabular-nums; text-align: right; min-width: 5.25rem; white-space: nowrap; }
                .actions { display: inline-flex; align-items: center; gap: 0.15rem; margin-top: 0.85rem; padding: 0.28rem 0.4rem; background: #141416; border: 1px solid rgba(255,255,255,.08); border-radius: 0.65rem; }
                button { font: inherit; width: 2.25rem; height: 2.25rem; padding: 0; display: grid; place-items: center; border: 0; border-radius: 999px; background: transparent; color: #e5e7eb; cursor: pointer; }
                button svg { width: 1.15rem; height: 1.15rem; display: block; }
                button:hover:not(:disabled) { background: rgba(255,255,255,.08); }
                button:disabled { opacity: 0.35; cursor: default; }
                dl { display: grid; gap: 0.85rem; margin: 0.85rem 0 0; }
                dl div { display: flex; flex-direction: column; gap: 0.1rem; }
                dt { color: var(--muted); font-size: 0.82rem; }
                dd { margin: 0; overflow-wrap: anywhere; font-size: 0.72rem; }
                ul { margin: 0; padding-left: 1.1rem; }
                li { margin: 0.35rem 0; }
                code { font-weight: 650; }
                .badge { display: inline-block; font-size: 0.75rem; font-weight: 700; letter-spacing: 0.02em; color: #991b1b; border: 1px solid #fecaca; border-radius: 999px; padding: 0 0.45rem; }
              </style>
            </head>
            <body>
              <main>
                {{banner}}
                <h1>Status</h1>
                <article class="card {{page.StateClass}}">
                  <p class="machine">GovCloud Atlassian MCP</p>
                  <p id="state">{{E(page.State)}}</p>
                  <dl>
                    <div>
                      <dt>Site</dt><dd id="site-host">{{E(page.SiteHost)}}</dd>
                    </div>
                    <div>
                      <dt>MCP URL</dt><dd id="mcp-url">{{E(page.McpUrl)}}</dd>
                    </div>
                  </dl>
                  <form method="post">
                    <div class="actions">
                      <button id="start" formaction="/start" aria-label="Start" {{Dis(page.Start)}}><svg viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M8 5.14v13.72a1 1 0 0 0 1.54.84l10.14-6.86a1 1 0 0 0 0-1.68L9.54 4.3A1 1 0 0 0 8 5.14z"/></svg></button>
                      <button id="stop" formaction="/stop" aria-label="Stop" {{Dis(page.Stop)}}><svg viewBox="0 0 24 24" aria-hidden="true"><rect x="6.5" y="6.5" width="11" height="11" rx="1.5" fill="currentColor"/></svg></button>
                      <button id="restart" formaction="/restart" aria-label="Restart" {{Dis(page.Restart)}}><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M21 12a9 9 0 1 1-2.64-6.36"/><path d="M21 3v6h-6"/></svg></button>
                    </div>
                  </form>
                </article>
                <h1>Tools</h1>
                <div id="tools">
                  {{tools}}
                </div>
              </main>
            </body>
            </html>
            """;
    }

    private static string E(string value) => WebUtility.HtmlEncode(value);

    private static string Dis(bool enabled) => enabled ? "" : "disabled";
}
