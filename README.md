Since April 2026, the Windows 10/11 RDP client shows a warning saying \"Unknown publisher\". From now on, .rdp files must be signed with *rdpsign*.

![RDP warning: unknown publisher](./RDP-not-valid-cert.webp)

It looks like you can solve this properly in an Active Directory environment using certificate services and GPOs. But what can you do on a machine that is not joined to a domain?

**Never run this script on the RDP server ! This warning message applies only to the client, not the server !!!**

- download the contents of this repository
- extract the ZIP into a directory of your choice
- put your .rdp file in the same directory
- run *sign-rdp.bat* (the script will request local administrator access)

This script will create a 10-year local CA, sign the .rdp file, and register the signer thumbprint in the registry.

Many thanks to [Qwen3.6-Plus](https://chat.qwen.ai/) for solving the issue and writing the entire code.