# Backing up and restoring the oo7 keyring

[Installation](../README.md) · [Repeated keyring prompts](troubleshooting.md#repeated-keyring-prompts)

Cloning these dotfiles restores desktop settings. Applications that use [oo7](https://github.com/linux-credentials/oo7) keep passwords, tokens and sometimes keys for encrypted data separately. Losing the drive can mean losing access to that data even if you can sign in to the application again.

**Keep two things you can access after a drive failure.**

- An encrypted backup of `~/.local/share/keyrings/` on a separate device. The login keyring on this setup is `v1/login.keyring`. Copy the whole directory to include any other collections.
- The password that unlocked the keyring **when you made the backup**. With password login and PAM this is usually your Linux login password. Keep it in a password manager you can open from another device. Older backups may need an earlier password.

Never commit keyring files, passwords or decrypted exports to Git. A password manager only has the items you saved there. It won't automatically restore the keyring for your apps.

## Make a backup

Include the directory in your regular encrypted backups. Keep several versions and make a fresh copy before reinstalling, changing drives or changing your login password.

For a manual copy, mount an encrypted backup drive and replace `/mnt/backup` below with its actual mount point. Run these commands in **Fish** as your regular user. The mount check prevents accidentally saving to the system drive when the backup drive is disconnected.

```fish
set drive /mnt/backup
set backup "$drive/oo7-"(date +%Y%m%d-%H%M%S)
mountpoint --quiet "$drive"
and mkdir -m 700 "$backup"
and cp -a ~/.local/share/keyrings "$backup/"
and echo "Saved $backup/keyrings"
```

## Check the copy before wiping a drive

Use the saved path from above. In a new shell, set `backup` to the dated directory first. The following command prompts for the old keyring password and uses `jq` to show only item labels. Check for an entry you recognize.

```fish
set keyring "$backup/keyrings/v1/login.keyring"
systemd-ask-password -n "Backup keyring password:" | \
    oo7-cli list -k "$keyring" -s - --json | \
    jq -r 'if length == 0 then error("No items decrypted") else .[].label end'
```

If a populated keyring appears empty, check the file and password before proceeding. A wrong password can produce an empty list. **Keep the original until you verify the copy.**

## Access one saved secret

For the live desktop keyring, use the attributes the application saved. Replace `service=example` with the actual attribute and value. These commands print the matching secret, so use a private terminal. Avoid running an unfiltered `oo7-cli list`, which can print every secret.

```fish
oo7-cli lookup --secret-only service=example
```

To read one item directly from the backup without importing it, use the same `keyring` path as above.

```fish
systemd-ask-password -n "Backup keyring password:" | \
    oo7-cli lookup -k "$keyring" -s - --secret-only service=example
```

## Recover after reinstalling

Sign in with your password and run `oo7-cli list-collections` to check the destination. Back up any existing keyring first. After verifying the old file, merge its items into the current default collection. This keeps existing entries when there is a conflict.

```fish
systemd-ask-password -n "Backup keyring password:" | \
    oo7-cli merge "$keyring" default --origin-secret - --on-conflict skip
```

Review the merge counts and test an application you rely on. If an entry was skipped, you can still look it up in the backup. Some applications also need their own data files or a fresh sign-in if a token has expired.
