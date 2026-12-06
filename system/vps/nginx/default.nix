{ lib, config, ... }:

let
  # The Cloudflare IP allowlist is shared by all tenants, so require our AOP client cert.
  mtlsOriginPull = ''
    ssl_client_certificate ${./cf-aop-ca.pem};
    ssl_verify_client on;
    ssl_verify_depth 1;

    if ($http_cf_worker) {
      return 403;
    }
  '';
in
{
  sops.secrets."api_token" = {
    sopsFile = ../../../secrets/vps/cloudflare.yaml;
    owner = "acme";
  };
  sops.templates."acme-env" = {
    owner = "acme";
    group = "acme";
    mode = "0400";
    content = ''
      CLOUDFLARE_DNS_API_TOKEN=${config.sops.placeholder.api_token}
    '';
  };

  services.nginx.enable = true;
  services.nginx.virtualHosts = {
    default = {
      serverName = "_";
      default = true;
      rejectSSL = true;
      locations."/".return = "444";
    };
    "petrovic.foo" = {
      locations."/" = {
        proxyPass = "http://127.0.0.1:3000";
        recommendedProxySettings = true;
      };
      forceSSL = true;
      enableACME = true;
      extraConfig = mtlsOriginPull;
    };
    "donate.petrovic.foo" = {
      root = "/var/www/donate.petrovic.foo";
      forceSSL = true;
      useACMEHost = "petrovic.foo";
      extraConfig = mtlsOriginPull;
    };
  };

  security.acme = {
    acceptTerms = true;
    defaults.email = "stefan@petrovic.foo";
    certs."petrovic.foo" = {
      dnsProvider = "cloudflare";
      webroot = null;
      environmentFile = config.sops.templates."acme-env".path;
      extraDomainNames = [ "*.petrovic.foo" ];
    };
  };
}
