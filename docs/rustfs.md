# RustFS

[RustFS](https://rustfs.com/) in the stack `docker/truenas/03-rustfs` on TrueNAS stores the backups
of the cluster. Traefik serves its S3 API at `https://s3.wyde.network` and its console at
`https://rustfs.wyde.network`. Its region is `eu-north-1`, and its data lives in
`/mnt/ssd-data/RustFS` on the NAS. The admin key in the 1Password item `rustfs` serves only the
administration.

## Buckets and Users

| Bucket           | Policy                   | 1Password item   | Client                                          |
| ---------------- | ------------------------ | ---------------- | ----------------------------------------------- |
| `cloudnative-pg` | `cloudnative-pg-private` | `cloudnative-pg` | CloudNativePG, as [cnpg.md](cnpg.md) describes. |
| `kopiur`         | `kopiur-private`         | `kopiur`         | Kopiur, as [kopiur.md](kopiur.md) describes.    |

- Each bucket has a user of the same name with the policy in the table. The client logs in as that
  user, with the user name as the access key and the password as the secret key. Each user has one
  policy and no group.
- No client uses the admin key or an access key of `admin`. Such a key has the policy `implied`,
  so it inherits every permission of `admin`. An access key that the console creates belongs to the
  account that is logged in.
- Every bucket is private and un-versioned and has neither lifecycle rules nor object lock. Barman
  and Kopia delete expired backups themselves. Versioning would keep each deleted object as an old
  version, a lifecycle rule could delete a file that a backup still needs, and object lock would
  block the deletions.

## Policies

`cloudnative-pg-private` allows what Barman needs, as [cnpg.md](cnpg.md) explains:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": ["s3:GetBucketLocation", "s3:ListBucket"],
      "Resource": ["arn:aws:s3:::cloudnative-pg"]
    },
    {
      "Effect": "Allow",
      "Action": ["s3:AbortMultipartUpload", "s3:DeleteObject", "s3:GetObject", "s3:PutObject"],
      "Resource": ["arn:aws:s3:::cloudnative-pg/*"]
    }
  ]
}
```

`kopiur-private` allows every action on its bucket. The key can already delete every object in the
bucket, so a shorter list of actions would protect little:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": ["s3:*"],
      "Resource": ["arn:aws:s3:::kopiur", "arn:aws:s3:::kopiur/*"]
    }
  ]
}
```

## Administration

The MinIO client manages RustFS from a workstation. The repository does not install it. The Arch
package `minio-client` names it `mcli`, as in this document, and other distributions name it `mc`.
RustFS does not implement every `mcli admin` command, and the console offers the same settings.

Each session starts with an alias for the admin key and ends with `mcli alias remove rustfs`,
because `mcli` stores the keys of an alias in plain text in `~/.mcli/config.json`:

```bash
mcli alias set rustfs https://s3.wyde.network \
  "$(op read op://Kubernetes/rustfs/RUSTFS_ACCESS_KEY)" \
  "$(op read op://Kubernetes/rustfs/RUSTFS_SECRET_KEY)"
```

### Add a Client

A new client gets its own bucket, policy and user. Its 1Password item holds the user name and a new
random password, and its policy file follows the examples above:

```bash
mcli mb rustfs/<bucket>
mcli admin policy create rustfs <bucket>-private <policy-file>
mcli admin user add rustfs <bucket> "$(op read op://Kubernetes/<item>/<secret-field>)"
mcli admin policy attach rustfs <bucket>-private --user <bucket>
```

`mcli admin policy create` replaces a policy of the same name, which changes the permissions of its
users at once.

### Verify the Setup

These commands show the users, their access keys and the groups. Each user is `enabled`, has its
own policy and belongs to no group. The list of access keys shows no key with `sts: false`. A key
with `sts: true` is temporary, such as a session of the console, and expires on its own.

```bash
mcli admin user info rustfs cloudnative-pg
mcli admin user info rustfs kopiur
mcli admin accesskey list rustfs --all
mcli admin group list rustfs
```

For each bucket, these commands print `private` and `un-versioned`, report that no lifecycle
configuration exists and that the bucket does not support locking, and list no incomplete uploads:

```bash
for bucket in cloudnative-pg kopiur; do
  mcli anonymous get "rustfs/${bucket}"
  mcli version info "rustfs/${bucket}"
  mcli ilm rule ls "rustfs/${bucket}"
  mcli retention info --default "rustfs/${bucket}"
  mcli ls --incomplete --recursive "rustfs/${bucket}"
done
```

A test with the key of each client proves its policy. With the key of CloudNativePG, the three
commands after the alias succeed, the next three fail with `Access Denied` and the last one lists
only the bucket `cloudnative-pg`:

```bash
mcli alias set cnpg-test https://s3.wyde.network \
  "$(op read op://Kubernetes/cloudnative-pg/POSTGRES_S3_ACCESS_KEY)" \
  "$(op read op://Kubernetes/cloudnative-pg/POSTGRES_S3_SECRET_KEY)"
echo test | mcli pipe cnpg-test/cloudnative-pg/zz-policy-test.txt
mcli cat cnpg-test/cloudnative-pg/zz-policy-test.txt
mcli rm cnpg-test/cloudnative-pg/zz-policy-test.txt
mcli ls cnpg-test/kopiur
echo test | mcli pipe cnpg-test/kopiur/zz-policy-test.txt
mcli mb cnpg-test/policy-test
mcli ls cnpg-test
mcli alias remove cnpg-test
```

The same commands with the key from the item `kopiur` and the two buckets swapped test the key of
Kopiur. The name of the test object starts with `zz`, because kopia reads the objects of its
repository by prefixes such as `p` and `q`.

### Check the Clients

After a change to RustFS, the clients show whether they still reach their buckets. Each
CloudNativePG cluster prints `True` while it archives WAL files, and the Kopiur repository prints
`True` while it reaches its bucket:

```bash
kubectl get clusters.postgresql.cnpg.io -A -o json | jq -r '.items[] | [.metadata.name,
  (.status.conditions[] | select(.type == "ContinuousArchiving") | .status)] | @tsv'
kubectl get clusterrepository nas \
  -o jsonpath='{.status.conditions[?(@.type=="BackendReachable")].status}{"\n"}'
```
