FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src
COPY src/GovCloud.AtlassianMcp/GovCloud.AtlassianMcp.csproj ./
RUN dotnet restore
COPY src/GovCloud.AtlassianMcp/ ./
RUN dotnet publish -c Release -o /app --no-restore

FROM mcr.microsoft.com/dotnet/aspnet:10.0
WORKDIR /app
COPY --from=build /app .
ENV PAGE_BIND_URL=http://127.0.0.1:18080
ENV MCP_BIND_URL=http://127.0.0.1:19000
ENV MCP_PUBLIC_URL=http://127.0.0.1:19000/mcp
ENV ASPNETCORE_HTTP_PORTS=
ENV ASPNETCORE_HTTPS_PORTS=
ENV ASPNETCORE_URLS=
ENTRYPOINT ["dotnet", "atlassian-mcp.dll"]
