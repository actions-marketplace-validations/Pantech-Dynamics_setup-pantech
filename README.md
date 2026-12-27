# setup-pantech

Installs the [Pantech Dynamics CLI](https://docs.pantechdynamics.com/cli) in a GitHub Actions job,
adds it to `PATH` and, if you give it one, makes your API key available to later steps as
`PANTECH_API_KEY`.

```yaml
- uses: Pantech-Dynamics/setup-pantech@v1
  with:
    api-key: ${{ secrets.PANTECH_API_KEY }}
- run: pantech vm list
```

- **Verified.** The archive is checked against the release's `SHA256SUMS` before it is unpacked,
  every time, including when it comes from the cache. A mismatch fails the step.
- **Cached.** The archive is kept with `actions/cache`, so later runs only fetch the checksum file.
- **Quiet about secrets.** The key is masked before anything else happens and is never printed.
- **Linux and macOS** runners, x86-64 and arm64 (`ubuntu-latest`, `ubuntu-24.04-arm`,
  `macos-latest`, self-hosted). The CLI has no Windows build.

## Inputs

| Input | Default | |
| --- | --- | --- |
| `version` | `latest` | The CLI version, such as `v0.20.0`. Pin it for repeatable builds |
| `api-key` | (none) | A Pantech API key (`PAN_…`), from a secret. Later steps of the job get it as `PANTECH_API_KEY` |
| `cache` | `true` | Cache the downloaded archive between runs |

## Outputs

| Output | |
| --- | --- |
| `version` | The installed version, such as `v0.20.0` |
| `path` | The full path of the `pantech` binary |
| `cache-hit` | `true` when the archive came from the cache |

## Keys and security

- **Use a key made for this repository alone.** Create it in the console under
  **Organization › API keys**, with the least access the workflow needs (a **Read only** key to
  list and check, **Read and write** to deploy) and the shortest expiry that suits you (keys always
  expire, after 7 to 365 days). Revoke it there the moment you suspect it leaked.
- **Store it as an environment secret** with required reviewers (Settings › Environments), and
  name that environment in the job (`environment: production`), so a deploy needs an approval and
  the key is only given to jobs on the branches you allow.
- **Keep `permissions:` minimal.** The action needs no `GITHUB_TOKEN` permissions at all:
  `permissions: { contents: read }` is enough for every example below.
- **Never expose the key to untrusted code.** Don't pass it to workflows triggered by
  `pull_request_target` or `workflow_run` that check out a pull request's code: anything that code
  runs can read the key. Plain `pull_request` workflows from forks get no secrets, which is what you
  want.
- **Pin the action.** `@v1` follows fixes; for the strictest supply chain, pin the full commit SHA
  of a release (`uses: Pantech-Dynamics/setup-pantech@<sha> # v1.0.0`) and let Dependabot update
  it.
- **For the registry, use a registry token, not an API key.** A registry token can only push or
  pull, and only to the repositories you choose (see the image example).
- The key is put in the job's environment for every later step. If only one step needs it, leave
  `api-key` out and set `PANTECH_API_KEY` on that step alone:

  ```yaml
  - uses: Pantech-Dynamics/setup-pantech@v1
  - run: pantech functions deploy hello ./hello --runtime nodejs24
    env:
      PANTECH_API_KEY: ${{ secrets.PANTECH_API_KEY }}
  ```

GitHub's OIDC tokens cannot be exchanged for a Pantech key yet, so a stored secret is needed.

## Examples

### Deploy a function

```yaml
name: deploy
on:
  push:
    branches: [main]

permissions:
  contents: read

jobs:
  deploy:
    runs-on: ubuntu-latest
    environment: production
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          persist-credentials: false
      - uses: Pantech-Dynamics/setup-pantech@v1
        with:
          version: v0.20.0
          api-key: ${{ secrets.PANTECH_API_KEY }}
      - name: Deploy
        run: pantech functions deploy hello ./hello --runtime nodejs24   # waits until it serves
```

### Build and push an image to the Pantech Container Registry

Make a `push` [registry token](https://docs.pantechdynamics.com/registry/ci-and-kubernetes) for
the repository and save it as the secret `PANTECH_REGISTRY_TOKEN`. This example needs no API key
and no CLI.

```yaml
name: image
on:
  push:
    tags: ["v*"]

permissions:
  contents: read

jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          persist-credentials: false
      - uses: docker/setup-buildx-action@f87e5991a6d7451dcb8d9637bfbc97413f497069 # v4.4.1
      - uses: docker/login-action@8aa5831fb8d48d8f76594c7ddde61ae58019f550 # v4.8.0
        with:
          registry: registry.pantechdynamics.com
          username: pantech
          password: ${{ secrets.PANTECH_REGISTRY_TOKEN }}
      - uses: docker/build-push-action@c3c9e263c25d99ce0380d002d59b67737d91b0dc # v7.4.0
        with:
          push: true
          tags: registry.pantechdynamics.com/acme/api/server:${{ github.ref_name }}
```

To log in with the CLI instead, send the registry token on standard input:
`printf '%s' "$PANTECH_REGISTRY_TOKEN" | pantech registry login --token-stdin`.

### Terraform with the Pantech provider

```yaml
name: terraform
on:
  pull_request:
  push:
    branches: [main]

permissions:
  contents: read

jobs:
  terraform:
    runs-on: ubuntu-latest
    environment: ${{ github.event_name == 'push' && 'production' || 'plan' }}
    env:
      PANTECHDYNAMICS_BASE_URL: https://api.pantechdynamics.com/public/v1
      PANTECHDYNAMICS_API_KEY: ${{ secrets.PANTECH_API_KEY }}
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          persist-credentials: false
      - uses: hashicorp/setup-terraform@dfe3c3f87815947d99a8997f908cb6525fc44e9e # v4.0.1
      - run: terraform init -input=false
      - run: terraform plan -input=false -out=tfplan
      - if: github.event_name == 'push'
        run: terraform apply -input=false tfplan
```

The provider reads `PANTECHDYNAMICS_API_KEY` and `PANTECHDYNAMICS_BASE_URL`, so the CLI is not
needed. Give pull requests a read-only key in a `plan` environment, and only `main` the write key
in `production`. OpenTofu works the same with `opentofu/setup-opentofu`.

### Ansible

```yaml
name: ansible
on:
  workflow_dispatch:

permissions:
  contents: read

jobs:
  configure:
    runs-on: ubuntu-latest
    environment: production
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          persist-credentials: false
      - uses: actions/setup-python@6d4fd22b20465ccc0f7354476588e8df7c9ca0e0 # v7.1.0
        with:
          python-version: "3.13"
      - uses: Pantech-Dynamics/setup-pantech@v1
        with:
          api-key: ${{ secrets.PANTECH_API_KEY }}
      - name: Install Ansible and the Pantech collection
        run: |
          python -m pip install ansible-core
          ansible-galaxy collection install pantechdynamics.cloud
      - name: Run the playbook
        env:
          SSH_PRIVATE_KEY: ${{ secrets.DEPLOY_SSH_KEY }}
        run: |
          install -m 700 -d ~/.ssh
          printf '%s\n' "$SSH_PRIVATE_KEY" > ~/.ssh/id_ed25519 && chmod 600 ~/.ssh/id_ed25519
          ansible-playbook -i inventory/pantech.yml site.yml
```

The `pantechdynamics.cloud` modules and inventory plugin read `PANTECH_API_KEY`, which this action
set. `inventory/pantech.yml` holds `plugin: pantechdynamics.cloud.instances`.

## Versioning

Releases follow semantic versioning. `@v1` always points at the newest `v1.x.y`; breaking changes
come as `v2`. See [CHANGELOG.md](CHANGELOG.md).

## Contributing and security

See [CONTRIBUTING.md](CONTRIBUTING.md). Report vulnerabilities privately as described in
[SECURITY.md](SECURITY.md).

## Licence

MIT. See [LICENSE](LICENSE).
