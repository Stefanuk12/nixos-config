{ lib, ... }:
let
  mkOption = lib.mkOption;
  types = lib.types;
in
{
  options.systemSettings = {
    sshKeys = mkOption {
      type = types.attrsOf (types.str);
      description = ''
        Everyone's SSH public keys. 
      '';
    };
  };

  config.systemSettings = {
    sshKeys = {
      "stefan@windows-pc" =
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEQOdcA45T5jqnvhSiFy0/QihCMJiNAjOqgyxYuvYNcS stefan@windows-pc";
      "stefan@home" =
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEFi4KQP6TuvmqGZj52ZERC2cbBh4zbQ4BlHytSLmi5R stefan@home";
      "stefan@home-pq" =
        "ssh-mldsa44-ed25519 AAAAE3NzaC1tbGRzYTQ0LWVkMjU1MTkAAAVA64Z+xozVY8Pi2tlnjlw1zC9SQVBAZKTO1DT2ROQPD3/PI7GQ02NPpsWLa959c44TFu9IDKiXjqKe7QKP2XE/65lTjO2zgExxeHMX9WrQxVA9Zb1B10bt1TaK5g8n4O35hmrrXXJVtLTP61K04/FahkEMlxmZdkJEGJNikoSZ2gSK+x3aH15L0iAEooL16nvMIPX7amweREno9ue3BVGJv/oHxCFJGLPdad2KjFo5h6h7K3mRRSwUyvQi1nLYhHClJQ1YVuJBul8R9qnc43xYsHMvZOJXSyJNPrBxaHGZz5fQboJDt2e9mxULHBiEn4JtUhs4GaeXE1KFGpLbh74PV/8mSjm15tiX89MKxxl6XTQmGt3HX2tjVi/dvGZzQxdqvcR5p6pCAmDwBxpqsDnkZUi85iTA4sLvo7LEBa0czqFyFBWcPgUzIlmvSkTmDWDakQq5NQZGO4BAhSy1lIAwQ7acunYNje6RVO/mvkL77gUdoQG3WLqiCe0oakK/YzxRishatM6EMRKc2VtAMKdwADPXoTY6GsF3Srj60iuK0a1zDdt0LCJ6KeZe3dkIGAlph0vMpuw/0cTXngxdJsUdwgxhTnDYvSrD2KfzP9RtDXYmm2IjHu5z7g933VyRuGZqvGgkVdbSvxqr2x7ACCBjdbKrzsVQffap3MWt1rCIZDfafYvQZPP+s0kkLlbfc8XbcVDk1rqhJN9yGcW3m4b+WL1tvVsVS5mwN3NccZDpYV8+H2WjJQC2yd7amVTC3iura5XeaKbWs5vxbaNSuy/Oey9Fb52rZV9okj/b5+PWg3tEGvI7QKzF3H53ZXGm6F+8LSlmNfvED7tJLp8Kljk0YtrHkuApIkHAxEdPjr9eFsD2kg8FsazaSpMOfqNmOIkiOqgpLrX9S7hdxPGN0irsorZdHXj4uLyf85F4NS3+IyKHQ+9bCuaAfrr/gU3Ih/WaHxWYCLYVhASKfT3vwWRlFycNW+VKeRkzSgtCQYXE5esnyfc7UBR99K2P4yjELfx6TtY19Enrq4b+3tT+DtJjV0uz7rrzoeB5QcGq8vpAKuhCBWXTohG6r/lEA+QqU50YGz7Bl3lMG4C/vuHc1EG7PfhE7cA41jSFWXoOTKAab+Zwq9LbNco9CCJDIAWj5qOPV7W0nGJE9uydGs2MEyIuA1mDTpxGMaegsTOlb0pBVQRwAjaDWn8giIudGSUBa0UJ0a0YZt3aRHDhwa71ey/FfkE4TeZMxi7xTZL3RUJHjT1/WfWr1RG+obvwqYHxitCtzG403ACoVzsFy8aXh/OpJ1UTOGp6lfsK6Y7F4HVYNlhjw2kOoSJnIr5ROCbgwrQhS5Mz9VcwnzXbTqLGrQY9ce+jt4/63TgzPhQm1cPMSKpUBew+Hk8zXx46L3GF8qvYbJWFj/2XHMexJ9HiJIwxjFbO7Hw89Jj6BtNqJg+xCLC6Pk5tX12vlYpIz9JE9XQeYGToEOXft38zCqRrMFRdYNAEu7ntRYAeyNh4rIfsw8KCcW02jKu0KdgcNkWrrMAbTw7lX5e6KMwCM0DK6ASX5vBfyjGx1wgBJFCikCnOY7Li77VdtwddBcEnjogA2SwGHoNpJHvRiyMg+golRu4yy4ksRWiUOUEywhfFZTtDB0rk1OqxWtYez5MyyXEo6Lz6unCsrpVDmzfxLzwBTqA6Z1tXLBQ9KV92+G5w2WDJT6zowZWdRC3xOvGbUq1q8XDJLrG/BNVOZPejsyhmuKWSBfEhWTcbfqzhRCbsNvNeK08lU3CkYIBntB/5mSNJvFcC stefan@home";
      "stefan@vps" =
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAIP/AfCKZdRKb+w2BdlpTLiK+6NqlYeONB26DF3Y+fw stefan@vps";
    };
  };
}
