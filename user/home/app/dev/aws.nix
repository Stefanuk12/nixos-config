{ pkgs, ... }:

{
  # Not `programs.awscli`: a store-symlinked ~/.aws/config breaks `aws login` / `aws configure sso`.
  home.packages = with pkgs; [
    awscli2
    # For the aws-core Claude Code plugin's `uvx mcp-proxy-for-aws-cli`.
    uv
  ];
}
