FROM mcr.microsoft.com/dotnet/aspnet:11.0.1 AS runtime
WORKDIR /app
ENV ASPNETCORE_HTTP_PORTS=8080
EXPOSE 8080
USER $APP_UID

FROM mcr.microsoft.com/dotnet/sdk:11.0.101 AS build
WORKDIR /src
COPY . .
RUN dotnet restore "PD.Products.Api/PD.Products.Api.csproj"
RUN dotnet publish "PD.Products.Api/PD.Products.Api.csproj" --configuration Release --no-restore --output /app/publish /p:UseAppHost=false

FROM runtime AS final
WORKDIR /app
COPY --from=build /app/publish .
ENTRYPOINT ["dotnet", "PD.Products.Api.dll"]
