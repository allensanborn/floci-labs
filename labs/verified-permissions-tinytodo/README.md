# verified-permissions-tinytodo

> TinyTodo's Cedar policies from the AWS open-source blog, decided by Floci's Amazon Verified Permissions instead of an authorizer compiled into the app, with the infrastructure in Terraform.

## What it shows

[TinyTodo](https://github.com/cedar-policy/cedar-examples/tree/99280344d5500be00940102033053cfdaee29a86/tinytodo) is the sample app from the AWS blog post [Using Open Source Cedar to Write and Enforce Custom Authorization Policies](https://aws.amazon.com/blogs/opensource/using-open-source-cedar-to-write-and-enforce-custom-authorization-policies/). Its Rust server links the Cedar SDK and calls `is_authorized` in process. Amazon Verified Permissions (AVP) is the managed service that makes the same decisions over an API.

This lab uses Terraform to load TinyTodo's unchanged `policies.cedar` and schema into a Floci AVP policy store, next to a Cognito user pool holding TinyTodo's users and teams. `run.sh` then replays the blog's session and checks every decision against what TinyTodo's own server returned:

- **`IsAuthorized`**: the app says who the principal is and passes the entities, the same request shape as TinyTodo's in-process call.
- **STRICT validation**: the policy store rejects a policy that doesn't match the schema (`resource.ownr`) when it is created, not when a request hits it.
- **Policy change, no deploy**: `terraform apply -var admin_policy=true` adds the blog's admin policy and flips `emina` from DENY to ALLOW. No application code changes.
- **`IsAuthorizedWithToken`**: a user signs in through Cognito, and AVP takes the principal and its teams from the ID token instead of trusting the caller.

## Stack

- Language / runtime: Terraform (or OpenTofu), Bash, AWS CLI v2, `jq`
- AWS services used: Amazon Verified Permissions, Amazon Cognito
- Anything else worth knowing: Floci evaluates Cedar in a sidecar container (`floci/floci-sidecar-cedar`) that it starts itself on the first Cedar call, so Floci needs the Docker socket mounted. The first apply waits for that image to pull. Terraform fetches `policies.cedar` from GitHub at a pinned commit, so the run needs network access.

## Run it

Assumes Floci is running on `localhost:4566`. If not:

```bash
docker run -d --name floci -p 4566:4566 \
  -v /var/run/docker.sock:/var/run/docker.sock \
  floci/floci:latest
```

Then:

```bash
./run.sh            # TF=tofu ./run.sh for OpenTofu; AWS_ENDPOINT_URL for a Floci on another port
./teardown.sh       # terraform destroy
```

A run ends like this:

```text
== 2. The blog's session, as IsAuthorized requests
   andrew  CreateList  Application::"TinyTodo" ALLOW  ok  policy 0: anyone may create a list
   andrew  GetList     List::"0"              ALLOW  ok  policy 1: owner
   andrew  UpdateTask  List::"0"              ALLOW  ok  policy 1: owner toggles a task
   aaron   GetList     List::"0"              ALLOW  ok  policy 2: interns are in list-0-readers
   aaron   UpdateTask  List::"0"              DENY   ok  readers are not editors
   kesha   GetList     List::"0"              DENY   ok  temp is not inside interns
   emina   GetList     List::"0"              DENY   ok  no admin policy yet
== 3. STRICT mode rejects a policy that doesn't match the schema
   rejected: ... (ValidationException) ... The Cedar policy failed STRICT schema validation ...
== 4. terraform apply -var admin_policy=true: no application change
   emina   GetList     List::"0"              ALLOW  ok  admin team
   emina   DeleteList  List::"0"              ALLOW  ok  admin team
   aaron   DeleteList  List::"0"              DENY   ok  interns are not admins
== 5. Signed in through Cognito: IsAuthorizedWithToken
   andrew  UpdateTask  List::"0"              ALLOW  ok  policy 1: token sub is list 0's owner
   aaron   GetList     List::"0"              ALLOW  ok  policy 2: Cognito group interns
   aaron   UpdateTask  List::"0"              DENY   ok  readers are not editors
   kesha   GetList     List::"0"              DENY   ok  temp is not inside interns
All decisions match TinyTodo.
```

## How it works

- **`infra/avp.tf`**: the policy store (STRICT), the schema, and one `aws_verifiedpermissions_policy` per statement in `policies.cedar`. AVP stores one static policy per statement, so Terraform drops comment lines and splits the file on `;`. STRICT mode validates each policy against the schema, so the policies depend on the schema resource.
- **Schema**: AVP's `PutSchema` takes only Cedar's JSON schema format. `tinytodo.cedarschema.json` is TinyTodo's `tinytodo.cedarschema` translated with the [Cedar CLI](https://crates.io/crates/cedar-policy-cli):

  ```bash
  cedar translate-schema --direction cedar-to-json -s tinytodo.cedarschema
  ```

  It keeps TinyTodo's `enum` entity type for `Application`, and Floci accepts that.
- **Entities**: TinyTodo's server holds users, teams and lists in memory and passes them to Cedar on each call. AVP keeps no entity state, so every request carries them. `entities.json` is the state at the end of the blog's session in AVP's typed format (`{"string": …}`, `{"entityIdentifier": …}`, `{"set": …}`). TinyTodo gives each list a fresh reader team and a fresh editor team. Sharing list 0 with `interns` as a reader makes `Team::"interns"` a member of `Team::"list-0-readers"`, which is what policy 2's `principal in resource.readers` walks.
- **`infra/cognito.tf`**: TinyTodo's users become Cognito users, and its teams become Cognito groups. The identity source maps the pool's users to `User` and its groups to `Team`. AVP names a Cognito principal `<user-pool-id>|<sub>` and a group `<user-pool-id>|<group>`, so the same policies match only if list 0's owner and the shared team use those IDs. `infra/outputs.tf` builds that second entities file (`token_entities`) from the pool ID and `andrew`'s `sub`. The principal is left out of it because it comes from the token.
- **Expected decisions** in `run.sh` were recorded by running TinyTodo's own Rust server (`tinytodo.py`) through the same session at the pinned commit, with the admin policy uncommented for step 4.
- **The password** for every Cognito user is the throwaway local value `testtest` (`var.user_password`).

## Try changing...

- Uncomment TinyTodo's policy 5 (`forbid` interns from `CreateList`) in a fork of `policies.cedar`, point `local.tinytodo_raw` at it, and add a `check aaron CreateList Application TinyTodo DENY` line. A `forbid` beats any `permit`.
- Policy 6 uses `principal.location like "DEF*"`. Add it and change `kesha`'s `location` in `entities.json` to see attribute-based decisions.
- Set `validation_settings { mode = "OFF" }` and watch step 3's typo policy get stored without complaint.
- Swap `--identity-token` for `--access-token` in `token_check`. Access-token claims land under `context.token` instead of on the principal.

## Further reading

- [Using Open Source Cedar to Write and Enforce Custom Authorization Policies](https://aws.amazon.com/blogs/opensource/using-open-source-cedar-to-write-and-enforce-custom-authorization-policies/): the AWS Open Source Blog post this lab follows (Mike Hicks, 10 May 2023). Its `git clone https://github.com/cedar-policy/tinytodo` URL no longer resolves. TinyTodo now lives in `cedar-examples`.
- [How we built Cedar with automated reasoning and differential testing](https://www.amazon.science/blog/how-we-built-cedar-with-automated-reasoning-and-differential-testing): the Amazon Science companion post (same author and date). It covers verification-guided development: proofs about formal models of Cedar's components, plus differential random testing that the production Rust code matches those models.
- [cedar-policy/cedar-examples `tinytodo/`](https://github.com/cedar-policy/cedar-examples/tree/99280344d5500be00940102033053cfdaee29a86/tinytodo) at the pinned commit: [`policies.cedar`](https://github.com/cedar-policy/cedar-examples/blob/99280344d5500be00940102033053cfdaee29a86/tinytodo/policies.cedar), [`tinytodo.cedarschema`](https://github.com/cedar-policy/cedar-examples/blob/99280344d5500be00940102033053cfdaee29a86/tinytodo/tinytodo.cedarschema), and the longer [`TUTORIAL.md`](https://github.com/cedar-policy/cedar-examples/blob/99280344d5500be00940102033053cfdaee29a86/tinytodo/TUTORIAL.md).
- [cedar-policy/cedar](https://github.com/cedar-policy/cedar): the Cedar language and SDK. The [Cedar docs and playground](https://www.cedarpolicy.com/) are at cedarpolicy.com.
- [Floci's Verified Permissions docs](https://github.com/floci-io/floci/blob/main/docs/services/verifiedpermissions.md): supported actions, the Cedar sidecar, and how tokens become principals.

## Credits

TinyTodo, its policies and its schema are by the Cedar team, Apache-2.0, from [cedar-policy/cedar-examples](https://github.com/cedar-policy/cedar-examples). `tinytodo.cedarschema.json` is a format translation of their schema, shipped under that license. See [`NOTICE`](NOTICE) and [`LICENSE-cedar-examples`](LICENSE-cedar-examples). The Verified Permissions port, Terraform, entity files and scripts are this lab's, under this repo's MIT license.

## Author

Allen Sanborn ([@allensanborn](https://github.com/allensanborn))
