FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /source

COPY src/Commerce.Api/Commerce.Api.csproj src/Commerce.Api/
COPY src/Application/Commerce.Application.csproj src/Application/
COPY src/Domain/Commerce.Domain.csproj src/Domain/
COPY src/Infrastructure/Commerce.Infrastructure.csproj src/Infrastructure/
RUN dotnet restore src/Commerce.Api/Commerce.Api.csproj

COPY src/ src/
RUN dotnet publish src/Commerce.Api/Commerce.Api.csproj -c Release --no-restore -o /app/publish

FROM alpine:3.22 AS smoke
RUN apk add --no-cache bash ca-certificates curl jq
COPY --chmod=755 .github/scripts/smoke-order.sh /usr/local/bin/smoke-order
USER 65534:65534
ENTRYPOINT ["/usr/local/bin/smoke-order"]

FROM mcr.microsoft.com/dotnet/aspnet:10.0
ARG COMMERCE_DEPLOYMENT=local
WORKDIR /app
ENV ASPNETCORE_HTTP_PORTS=8080
ENV COMMERCE_DEPLOYMENT=${COMMERCE_DEPLOYMENT}
EXPOSE 8080
COPY --from=build /app/publish .
USER $APP_UID
ENTRYPOINT ["dotnet", "Commerce.Api.dll"]
