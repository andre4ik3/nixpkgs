{
  lib,
  kernelPackages ? null,
  amneziawg,
  ...
}:
let
  wg-snakeoil-keys = import ./snakeoil-keys.nix;
  peer = import ./make-peer.nix;
  command = if amneziawg then "awg" else "wg";
in
{
  name = "${if amneziawg then "amneziawg" else "wireguard"}-networkd";
  meta.maintainers = with lib.maintainers; [ majiir ];

  defaults =
    { pkgs, ... }:
    {
      # Keep the unmerged systemd support local to this test.
      systemd.package = lib.mkIf amneziawg (
        pkgs.systemd.overrideAttrs (old: {
          patches = (old.patches or [ ]) ++ [
            ./patches/systemd-0001-include-add-AmneziaWG-3.1-UAPI-definitions.patch
            ./patches/systemd-0002-network-add-AmneziaWG-support.patch
            ./patches/systemd-0003-network-match-WireGuard-IPv6LL-handling.patch
          ];
        })
      );
      networking.wireguard.interfaces.wg0 = {
        type = if amneziawg then "amneziawg" else "wireguard";
        extraOptions = lib.optionalAttrs amneziawg {
          Jc = 5;
          Jmin = 10;
          Jmax = 42;
          S1 = 60;
          S2 = 90;
          H1 = "100-200";
          H2 = 300;
          H3 = 400;
          H4 = 500;
          I1 = "<b 0x01020304><r 16>";
          RandomTrailers = "yes";
        };
      };
    };

  nodes = {
    peer0 = peer {
      ip4 = "192.168.0.1";
      ip6 = "fd00::1";
      extraConfig =
        { lib, pkgs, ... }:
        {
          boot.kernelPackages = lib.mkIf (kernelPackages != null) (kernelPackages pkgs);
          networking.firewall.allowedUDPPorts = [ 23542 ];
          networking.wireguard.useNetworkd = true;
          networking.wireguard.interfaces.wg0 = {
            ips = [
              "10.23.42.1/32"
              "fc00::1/128"
            ];
            listenPort = 23542;
            fwMark = "0x6e6978";

            # !!! Don't do this with real keys. The /nix store is world-readable!
            privateKeyFile = toString (pkgs.writeText "privateKey" wg-snakeoil-keys.peer0.privateKey);

            peers = lib.singleton {
              allowedIPs = [
                "10.23.42.2/32"
                "fc00::2/128"
              ];

              # !!! Don't do this with real keys. The /nix store is world-readable!
              presharedKeyFile = toString (pkgs.writeText "presharedKey" wg-snakeoil-keys.presharedKey);

              inherit (wg-snakeoil-keys.peer1) publicKey;
            };
          };
        };
    };

    peer1 = peer {
      ip4 = "192.168.0.2";
      ip6 = "fd00::2";
      extraConfig =
        { lib, pkgs, ... }:
        {
          boot.kernelPackages = lib.mkIf (kernelPackages != null) (kernelPackages pkgs);
          networking.wireguard.useNetworkd = true;
          networking.wireguard.interfaces.wg0 = {
            ips = [
              "10.23.42.2/32"
              "fc00::2/128"
            ];
            listenPort = 23542;
            fwMark = "30567";

            # !!! Don't do this with real keys. The /nix store is world-readable!
            privateKeyFile = toString (pkgs.writeText "privateKey" wg-snakeoil-keys.peer1.privateKey);

            peers = lib.singleton {
              allowedIPs = [
                "0.0.0.0/0"
                "::/0"
              ];
              endpoint = "192.168.0.1:23542";
              persistentKeepalive = 25;

              # !!! Don't do this with real keys. The /nix store is world-readable!
              presharedKeyFile = toString (pkgs.writeText "presharedKey" wg-snakeoil-keys.presharedKey);

              inherit (wg-snakeoil-keys.peer0) publicKey;
            };
          };
        };
    };
  };

  testScript = ''
    start_all()

    peer0.systemctl("start network-online.target")
    peer0.wait_for_unit("systemd-networkd-wait-online.service")

    peer1.systemctl("start network-online.target")
    peer1.wait_for_unit("systemd-networkd-wait-online.service")

    peer1.succeed("ping -c5 fc00::1")
    peer1.succeed("ping -c5 10.23.42.1")

    with subtest("Has PSK set"):
      peer0.succeed("${command} | grep 'preshared key'")
      peer1.succeed("${command} | grep 'preshared key'")

    with subtest("Has FwMark set"):
      peer0.succeed("${command} | grep '0x6e6978'")
      peer1.succeed("${command} | grep '0x7767'")
  ''
  + lib.optionalString amneziawg ''
    with subtest("AmneziaWG options"):
      for peer in (peer0, peer1):
        output = peer.succeed("awg showconf wg0").splitlines()
        assert "Jc = 5" in output
        assert "H1 = 100-200" in output
        assert "I1 = <b 0x01020304><r 16>" in output
        assert "RandomTrailers = on" in output
  '';
}
