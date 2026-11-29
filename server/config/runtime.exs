import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# Sentry Configuration. Empty strings are truthy in Elixir, so the bare
# `if System.get_env(...)` check would try to configure Sentry with dsn: ""
# (which the library rejects, crashing boot). Treat both nil and "" as
# "not configured". Production only: a DSN left in a local .env otherwise
# reports every dev crash and every failing test as an issue.
sentry_dsn = System.get_env("SERVER_SENTRY_DSN")

if config_env() == :prod and sentry_dsn not in [nil, ""] do
  config :sentry, dsn: sentry_dsn

  # The image's tag, baked in at build (see docker/Dockerfile-server). With a
  # release on each event, an issue can be resolved "in the next release" and
  # only reopens when a newer build still has it.
  case System.get_env("APP_VERSION") do
    version when is_binary(version) and version != "" -> config :sentry, release: version
    _ -> :ok
  end
end

# Deepgram API key — optional. Real-time transcription / voice-bot features
# need it, but CE must boot fine without it.
case System.get_env("DEEPGRAM_API_KEY") do
  key when is_binary(key) and key != "" -> config :comcent, :deepgram, api_key: key
  _ -> :ok
end

# Base URL is separate from the key check above — self-hosters can point
# this at any Deepgram-API-compatible endpoint (e.g. a local proxy) even
# without changing the key.
config :comcent, :deepgram,
  base_url: System.get_env("DEEPGRAM_BASE_URL", "https://api.deepgram.com/v1")

# AWS Configuration
aws_access_key_id =
  System.get_env("AWS_ACCESS_KEY_ID", "")

aws_secret_access_key =
  System.get_env("AWS_SECRET_ACCESS_KEY", "")

aws_region = System.get_env("BUCKET_REGION", "us-east-1")
s3_endpoint_url = System.get_env("S3_ENDPOINT_URL")

s3_config =
  case s3_endpoint_url do
    nil ->
      []

    "" ->
      []

    url ->
      uri = URI.parse(url)

      [
        scheme: "#{uri.scheme}://",
        host: uri.host,
        port: uri.port
      ]
  end

config :ex_aws,
  debug_requests: true,
  json_codec: Jason,
  access_key_id: aws_access_key_id,
  secret_access_key: aws_secret_access_key,
  region: aws_region,
  service: :s3,
  http_client: ExAws.Request.Hackney

config :ex_aws, :s3, s3_config

# Storage bucket configuration
storage_bucket_name =
  System.get_env("STORAGE_BUCKET_NAME") ||
    raise """
    environment variable STORAGE_BUCKET_NAME is missing.
    """

config :comcent, :storage, bucket_name: storage_bucket_name

# OpenAI API key — optional. Summarization / function-calling / voice-bot
# features need it, but CE must boot fine without it.
case System.get_env("OPENAI_API_KEY") do
  key when is_binary(key) and key != "" -> config :comcent, :openai, api_key: key
  _ -> :ok
end

# Base URL is separate from the key check above — self-hosters can point
# this at any OpenAI-API-compatible endpoint (e.g. a self-hosted LiteLLM
# proxy) instead of OpenAI directly, even without changing the key.
config :comcent, :openai,
  base_url: System.get_env("OPENAI_BASE_URL", "https://api.openai.com"),
  reasoning_effort: System.get_env("OPENAI_REASONING_EFFORT", "none")

# AI model names. A vendor retirement (OpenAI shuts gpt-4.1 and gpt-4o-mini
# down on 14 January 2027, deprecated since 14 October 2026) should be a
# redeploy with a new value here, not a code change, so every name is
# overridable. The whole map is replaced rather than merged, which is why the
# defaults from config/config.exs are repeated; keep the two in step.
config :comcent, :models, %{
  daily_summary: System.get_env("MODEL_SUMMARY") || "gpt-6-luna",
  chat_default: System.get_env("MODEL_CHAT") || "gpt-6-luna",
  embedding: System.get_env("MODEL_EMBEDDING") || "text-embedding-3-small",
  transcription: System.get_env("MODEL_TRANSCRIPTION") || "nova-3"
}

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/comcent start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :comcent, ComcentWeb.Endpoint, server: true
end

if config_env() == :prod do
  database_url =
    System.get_env("DATABASE_URL") ||
      raise """
      environment variable DATABASE_URL is missing.
      For example: ecto://USER:PASS@HOST/DATABASE
      """

  maybe_ipv6 = if System.get_env("ECTO_IPV6") in ~w(true 1), do: [:inet6], else: []

  config :comcent, Comcent.Repo,
    # ssl: true,
    url: database_url,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "10"),
    socket_options: maybe_ipv6,
    ssl: System.get_env("POSTGRES_SSL_ENABLED", "true") |> String.downcase() == "true",
    ssl_opts: [
      verify: :verify_none
    ],
    types: Comcent.PostgrexTypes

  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  host =
    System.get_env("PHX_HOST") ||
      case System.get_env("PUBLIC_BASE_URL") do
        nil -> nil
        "" -> nil
        url -> URI.parse(url).host
      end ||
      "example.com"

  port = String.to_integer(System.get_env("PORT") || "4000")

  config :comcent, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :comcent, ComcentWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [
      # Enable IPv6 and bind on all interfaces.
      # Set it to  {0, 0, 0, 0, 0, 0, 0, 1} for local network only access.
      # See the documentation on https://hexdocs.pm/bandit/Bandit.html#t:options/0
      # for details about using IPv6 vs IPv4 and loopback vs public addresses.
      ip: {0, 0, 0, 0, 0, 0, 0, 0},
      port: port
    ],
    secret_key_base: secret_key_base

  # ## SSL Support
  #
  # To get SSL working, you will need to add the `https` key
  # to your endpoint configuration:
  #
  #     config :comcent, ComcentWeb.Endpoint,
  #       https: [
  #         ...,
  #         port: 443,
  #         cipher_suite: :strong,
  #         keyfile: System.get_env("SOME_APP_SSL_KEY_PATH"),
  #         certfile: System.get_env("SOME_APP_SSL_CERT_PATH")
  #       ]
  #
  # The `cipher_suite` is set to `:strong` to support only the
  # latest and more secure SSL ciphers. This means old browsers
  # and clients may not be supported. You can set it to
  # `:compatible` for wider support.
  #
  # `:keyfile` and `:certfile` expect an absolute path to the key
  # and cert in disk or a relative path inside priv, for example
  # "priv/ssl/server.key". For all supported SSL configuration
  # options, see https://hexdocs.pm/plug/Plug.SSL.html#configure/1
  #
  # We also recommend setting `force_ssl` in your config/prod.exs,
  # ensuring no data is ever sent via http, always redirecting to https:
  #
  #     config :comcent, ComcentWeb.Endpoint,
  #       force_ssl: [hsts: true]
  #
  # Check `Plug.SSL` for all available options in `force_ssl`.

  # LibCluster Configuration
  cluster_strategy = System.get_env("CLUSTER_STRATEGY", "gossip")

  libcluster_config =
    case cluster_strategy do
      "kubernetes" ->
        [
          k8s: [
            strategy: Cluster.Strategy.Kubernetes,
            config: [
              kubernetes_selector: System.get_env("K8S_SELECTOR", "app=comcent"),
              kubernetes_node_basename: System.get_env("K8S_NODE_BASENAME", "comcent")
            ]
          ]
        ]

      "gossip" ->
        [
          gossip: [
            strategy: Cluster.Strategy.Gossip
          ]
        ]

      other ->
        IO.puts("Warning: Unknown cluster strategy: #{other}, defaulting to gossip")

        [
          gossip: [
            strategy: Cluster.Strategy.Gossip
          ]
        ]
    end

  config :libcluster, topologies: libcluster_config
end

redis_url = System.get_env("REDIS_URL")

if redis_url do
  config :comcent, :redis, Redix.URI.to_start_options(redis_url)
else
  IO.puts("No Redis URL found")
end

# SBC RPC Configuration (Kamailio in EE-style topologies; CE uses the in-tree Go SBC)
sbc_ip =
  System.get_env("SBC_IP") ||
    raise """
    environment variable SBC_IP is missing.
    For example: 192.168.1.100
    """

rpc_api_token =
  System.get_env("RPC_API_TOKEN") ||
    raise """
    environment variable RPC_API_TOKEN is missing.
    """

# SBC_PUBLIC_IP is the address carriers see this deployment's SIP traffic come
# from and send it to: the SBC's public, carrier-facing address, not SBC_IP. It
# is shown on the SIP trunk page so customers can whitelist it with their
# carrier. Optional; when unset the page shows no address rather than a wrong
# one.
config :comcent, :sbc,
  ip: sbc_ip,
  public_ip: System.get_env("SBC_PUBLIC_IP"),
  rpc_api_token: rpc_api_token

# Provisioning targets for numbers imported from a telephony provider.
#
# SBC_SIP_FQDN is where the provider sends inbound calls: a stable public name
# for this deployment's SBC. Optional; when unset SBC_PUBLIC_IP is used.
#
# TWILIO_SIGNALING_CIDRS become sip_trunks.inbound_ips, the ACL the SBC accepts
# calls from. Twilio's guidance is to allow every region rather than the nearest
# edge, so failover between regions keeps working. These change over time, which
# is why they are configuration and not a literal in the code.
config :comcent, :provisioning,
  sbc_sip_fqdn: System.get_env("SBC_SIP_FQDN"),
  twilio_signaling_cidrs:
    System.get_env(
      "TWILIO_SIGNALING_CIDRS",
      Enum.join(
        [
          # North America
          "54.172.60.0/30",
          "54.244.51.0/30",
          # Europe
          "54.171.127.192/30",
          "35.156.191.128/30",
          # Asia-Pacific
          "54.65.63.192/30",
          "54.169.127.128/30",
          "54.252.254.64/30",
          # South America
          "177.71.206.192/30"
        ],
        ","
      )
    )
    |> String.split(",", trim: true)
    |> Enum.map(&String.trim/1)

# Encryption key for provider credentials at rest. 32 bytes, base64.
# Generate with: :crypto.strong_rand_bytes(32) |> Base.encode64()
#
# Optional. Without it the credentials are stored unencrypted and the server
# says so at boot. Once set it must be kept: losing it makes every credential
# saved with it undecryptable, and those accounts have to be reconnected.
config :comcent, Comcent.Vault,
  key:
    System.get_env("PROVIDER_CREDENTIALS_KEY") ||
      if(config_env() == :test, do: Base.encode64(:binary.copy(<<0>>, 32)))

# Internal API as FreeSWITCH reaches it on the private network. Prompt
# playback URLs handed to FreeSWITCH are built from it, so it must never be
# the public URL. The default matches the compose service name, so installs
# whose .env doesn't set it still get an absolute URL.
config :comcent,
       :internal_api_base_url,
       System.get_env("INTERNAL_API_BASE_URL", "http://server:4000/internal-api")

# RabbitMQ Configuration
rabbitmq_url =
  System.get_env("RABBITMQ_URL") ||
    raise """
    environment variable RABBITMQ_URL is missing.
    For example: amqp://user:pass@localhost:5672
    """

config :comcent, :rabbitmq, url: rabbitmq_url

# Authentication Configuration
password_enabled =
  System.get_env("AUTH_PASSWORD_ENABLED", "true")
  |> String.downcase()
  |> then(&(&1 in ["true", "1", "yes"]))

oidc_providers =
  System.get_env("AUTH_OIDC_PROVIDERS_JSON", "{}")
  |> Jason.decode!()

# Comma-separated list of email domains that may self-register (e.g.
# "acme.com,acme.co.uk"). Empty by default → invite-only.
allowed_signup_domains =
  System.get_env("ALLOWED_SIGNUP_DOMAIN", "")
  |> String.split(",")
  |> Enum.map(&String.trim/1)
  |> Enum.map(&String.downcase/1)
  |> Enum.reject(&(&1 == ""))

config :comcent, :auth,
  password_enabled: password_enabled,
  oidc_providers: oidc_providers,
  allowed_signup_domains: allowed_signup_domains

# Terms of Use and Privacy Policy users accept before using the app
# (Comcent.Terms). Optional and off by default: with TERMS_URL unset no one is
# asked. Set, all three are needed. TERMS_VERSION names the wording in force
# (e.g. 2026-09-28); changing it asks every user to accept again.
terms_env = fn name ->
  case System.get_env(name, "") |> String.trim() do
    "" -> nil
    value -> value
  end
end

terms_url = terms_env.("TERMS_URL")
privacy_url = terms_env.("PRIVACY_URL")
terms_version = terms_env.("TERMS_VERSION")

if terms_url && !(privacy_url && terms_version) do
  raise """
  TERMS_URL is set, so PRIVACY_URL and TERMS_VERSION must be set too.
  For example:
      TERMS_URL=https://example.com/terms-of-use
      PRIVACY_URL=https://example.com/privacy-policy
      TERMS_VERSION=2026-09-28
  Unset TERMS_URL to not ask users to accept any terms.
  """
end

config :comcent, :terms,
  terms_url: terms_url,
  privacy_url: privacy_url,
  version: terms_version

# Email Configuration
# The test suite keeps config/test.exs's Swoosh.Adapters.Test: runtime.exs
# runs after it on every boot, so an unconditional SMTP adapter here would
# replace it and send test emails to a server that isn't there.
if config_env() != :test do
  case String.trim(System.get_env("SMTP_URL") || "") do
    # Email is optional: with no SMTP server, emails (invites, password
    # resets) are written to the server log instead of being sent, so an
    # admin can still pick an invite link out of `docker compose logs server`.
    "" ->
      config :comcent, Comcent.Mailer,
        adapter: Swoosh.Adapters.Logger,
        level: :info,
        log_full_email: true

    smtp_url ->
      smtp_uri = URI.parse(smtp_url)

      unless smtp_uri.scheme in ["smtp", "smtps"] and smtp_uri.host do
        raise """
        environment variable SMTP_URL is invalid.
        Expected format: smtp://username:password@mail.example.com:587
        """
      end

      smtp_username =
        if smtp_uri.userinfo,
          do: URI.decode_www_form(smtp_uri.userinfo |> String.split(":") |> hd()),
          else: ""

      smtp_password =
        case smtp_uri.userinfo do
          nil ->
            ""

          userinfo ->
            case String.split(userinfo, ":", parts: 2) do
              [_username, password] -> URI.decode_www_form(password)
              [_username] -> ""
            end
        end

      smtp_port =
        cond do
          is_integer(smtp_uri.port) ->
            smtp_uri.port

          smtp_uri.scheme == "smtps" ->
            465

          true ->
            587
        end

      config :comcent, Comcent.Mailer,
        adapter: Swoosh.Adapters.SMTP,
        relay: smtp_uri.host,
        port: smtp_port,
        username: smtp_username,
        password: smtp_password,
        ssl: smtp_uri.scheme == "smtps",
        tls: if(smtp_uri.scheme == "smtps", do: :never, else: :if_available),
        auth: :if_available,
        retries: 2,
        no_mx_lookups: false
  end
end

config :swoosh, :api_client, false

# Email Configuration
source_email =
  System.get_env("SOURCE_EMAIL") ||
    raise """
    environment variable SOURCE_EMAIL is missing.
    """

config :comcent, Comcent.Mailer, source_email: source_email

# Domain Configuration — derive everything from PUBLIC_BASE_URL.
# Self-hosters only set PUBLIC_BASE_URL (e.g. https://cpaas.example.com).
# Individual vars (PUBLIC_ROOT_URL, SIP_USER_ROOT_DOMAIN, APP_BASE_URL) still
# work as overrides for unusual deployments.
public_base_url = System.get_env("PUBLIC_BASE_URL")

base_uri =
  case public_base_url do
    nil -> nil
    "" -> nil
    url -> URI.parse(url)
  end

public_root_url =
  System.get_env("PUBLIC_ROOT_URL") ||
    public_base_url ||
    raise """
    environment variable PUBLIC_BASE_URL is missing.
    Example: PUBLIC_BASE_URL=https://cpaas.example.com
    """

config :comcent, :public_root_url, public_root_url

sip_user_root_domain =
  System.get_env("SIP_USER_ROOT_DOMAIN") ||
    (base_uri && base_uri.host) ||
    raise """
    environment variable PUBLIC_BASE_URL is missing.
    Example: PUBLIC_BASE_URL=https://cpaas.example.com
    """

config :comcent, :sip_user_root_domain, sip_user_root_domain

app_base_url =
  System.get_env("APP_BASE_URL") ||
    System.get_env("PUBLIC_APP_BASE_URL") ||
    public_base_url ||
    "https://app.example.com"

config :comcent, :app_base_url, app_base_url
