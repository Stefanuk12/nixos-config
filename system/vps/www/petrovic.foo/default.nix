# petrovic.foo: the Leptos server from github:Stefanuk12/petrovic_foo, proxied to by nginx.
#
# The site isn't built here. Its CI builds it, signs the closure, `nix copy`s it in as `deploy`
# and points the profile below at it, so a site update needs no system rebuild. `deploy` isn't a
# trusted Nix user; the store only accepts its paths because they carry the CI's signature.
{ pkgs, ... }:

let
  profile = "/nix/var/nix/profiles/per-user/deploy/petrovic-foo";
  cacheDir = "/var/cache/petrovic-foo";
in
{
  users.users.deploy = {
    isSystemUser = true;
    group = "deploy";
    shell = pkgs.bashInteractive;
    home = "/var/lib/deploy";
    createHome = true;
    openssh.authorizedKeys.keys = [
      "restrict ssh-mldsa44-ed25519 AAAAE3NzaC1tbGRzYTQ0LWVkMjU1MTkAAAVAcKNsUkSoDqvGiBeWhTBeFv8t7vGtWplXmz72aE1JrcocvndcBevkN1FiBPvaOcE82VsbMRCoK5gbJ5lP9R/poR71Z0VKI8NR1hpHRSLqo1lSJaeWbmBWwUR8o9qV5dHjVWvJU62H8FR1gwVYdFae+PJhKttCGskv5gYpMuQXOFMP4aBF/uIRMGfMfrdFUGqPNqdn/iWVWbHbLfEXBazqhX5EKQa36PmmAUvZ5KkLoRjBj6Ro6/9E9BExDapxfnTjsv9dQe9lBN+x42ZRYMRbAV9HWj9/7mlNaeIvYn4/VoQ1FtZGWOJppBPNDUrcwsKs+FvFhpj75eIbHoxSvkC+ELZK1AZkVEnfjAgYuyEOtCCZ7xtOpofkJxwhgUlk0+XyjuY/jVL4k8ezTX4tMthuzqumDlDv3sHfcjRsJ7ugK8rGpQSYmNjdGxZqH4XqObaeLBxh+c7f2ZN1H2sLrfMQYc4rERBv+B2csQd7XKA8xGiB/vHSldGZeyHlrE7ENLcAHzvEYjzF60zPdyXl2xKBuzr+fF9VlWsoVCvYR5THlWldcd5334iJnF4P1lnN75JiM90/9G9srGy/PBax5rPN5c9y4dk6YLKornVVfkPohU4s4LFOoGcqCPDmYQ5GdKyA5+H2856aqqp8kFE9SWm15BGA0hUbjH4QSHyrODdXgiqGGfbNqHiPGv6XheyB2hdlGKBSAB7/7v1XeDaX3vd5z9rGy1iE+stvF6LNQuM9wnYLiU9+jb4+K6T1i2nE1rUmzG764dQ6J/WBDTLVNXNWmBIQHLP0SYNZgC0Qe/sdHhCJD99Ytg854u+rckUXJf8LO5BIhqRFrphVqO9YR73ezjnXdS1KMz/9ivmRSGvK3Pfj2mHJdFTcLSe4sG2bKbr8d2nlnxb8PwzbF/1ATCepFgPR5c6FBMHMbuVCKpFAdvB3D6vuM0XvQ5HXgcPwhyMp3sHvPzbekexjjAZrQ6UDC8qnmO3+TJP7akl+0QcCFf5eWvIH8wJXp6Nju25X+7pF0pVNnemw7vBqz24Q/wL8p00G1JjtYAc0MNu2zcmzut0MlrbM0pRX1UBmHYIyowuzY/sEryC4lC1XIZPuWuflsrVTrD4OgrZ2Vz54gcf6UDdhZeXVgaXKkKzrz5x1d45F3jO8YIahQUoCKgfmk49XCx5KRFlAZB8ll8zCQSLWp5WtRB63lBBybp+k7EI4EbUs0MagSUcluTwkmhDGsOTxayPZdVcoSQrISbyPNF7n050muR0cDnMxIgEUQqMsRMeMxxkXJjvxyKKalTDg0aZYVFJyTDkcIJqyeEu7Ugs95urfUjJD+X7CVtF3ihxMcC70lnrHzrVpKVMqZvATYFYg2j7RQjTz5enc+gPZD6T5Sl1zAopFWCg2/ouhFhgcrg1I7+c6I3cGi6wRfuEdhrQ1E83sELpiryaq/cwWP5UxcJpGO49CXjtOa17B7DaUQnI5Mg+9WEsTF/VbVsmNR5sBtQ58yZw9Ata2gS7mF4M0+dYOYAz/Vq0a73vbaqDDMcC2/XZ9IArTgoWeEjN7RE7JdiN8EHUgbpkbfi9WmAYzyWu4zsnsU276BXTX1HhXedW4e39qzzGm7+CUo1dW+JUnGkp1Q1KXwTwgKJ8IwIKnuE6MOt453RjNBvGu/57/WRHxzuYD7Y+12zoYfmNzYuCfveoeoZYujzfcN95rQKnPPkjYQKbwvW+c6LIgvqw65sDbeb4FHZmp5ec5HRYVjLb3L292DZMAYtPawZWjZWqBKqUnLXK/cTIjPPCxtvH50e5q petrovic_foo CI deploy"
    ];
  };
  users.groups.deploy = { };

  nix.settings.extra-trusted-public-keys = [
    "petrovic-foo-ci-1:INZe4XmxbgWsF0qPWK1MZZpJW1Yl6AFBb2ncCv30CsQ="
  ];

  # Under /nix/var/nix/profiles so the deployed build is a GC root.
  systemd.tmpfiles.rules = [ "d /nix/var/nix/profiles/per-user/deploy 0755 deploy deploy - -" ];

  security.sudo.extraRules = [
    {
      users = [ "deploy" ];
      commands = [
        {
          command = "/run/current-system/sw/bin/systemctl restart petrovic-foo.service";
          options = [ "NOPASSWD" ];
        }
      ];
    }
  ];

  systemd.services.petrovic-foo = {
    description = "petrovic.foo";
    wantedBy = [ "multi-user.target" ];
    after = [ "network.target" ];
    # Skipped until the first deploy creates the profile.
    unitConfig.ConditionPathExists = profile;

    environment = {
      LEPTOS_SITE_ADDR = "127.0.0.1:3000";
      RESUME_CACHE_DIR = cacheDir;
      # latexmk writes its font caches under $HOME.
      HOME = cacheDir;
    };

    serviceConfig = {
      ExecStart = "${profile}/bin/petrovic_foo";
      Restart = "on-failure";
      DynamicUser = true;
      CacheDirectory = "petrovic-foo";

      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
      PrivateDevices = true;
      ProtectKernelTunables = true;
      ProtectKernelModules = true;
      ProtectControlGroups = true;
      RestrictAddressFamilies = [
        "AF_INET"
        "AF_INET6"
        "AF_UNIX"
      ];
      RestrictNamespaces = true;
      LockPersonality = true;
      SystemCallArchitectures = "native";
    };
  };
}
