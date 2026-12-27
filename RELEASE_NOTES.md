## 3.0.3

This update makes machine actions and server connections safer. Your servers and tokens are kept.

- Actions always go to the server on screen, even if you switch servers while one is starting. ProxmoxBar checks the machine again right before acting and follows it if it moved to another node.
- A machine shows its new state only once Proxmox confirms it. Task warnings and unconfirmed results are now reported.
- When you have approved a server's certificate, any different certificate is refused before your token is sent.
- A server is saved only after a successful connection, and stored servers that cannot be read are never overwritten.
- Settings and Quit are available before you add a server.
- Explore the app with sample data before connecting a server.
- Storage with an unknown status is labelled as such and left out of the total.

## 3.0.2

The dashboard uses less vertical space for its header, leaving more room for the machine and storage lists.

## 3.0.1

The widget appears in the macOS widget gallery again. Choose **Edit Widgets** on the desktop, add ProxmoxBar and select a server.

## 3.0.0

Requires macOS 15 or later, including macOS 27 Golden Gate. After upgrading from 2.x, add your servers again with their addresses and API tokens.

- Show cluster CPU or the running guest count in the menu bar.
- Add small or medium widgets for individual servers.
- Receive guest and node status notifications across all configured servers.
- See connection failures in the dashboard when cluster data cannot be refreshed.
