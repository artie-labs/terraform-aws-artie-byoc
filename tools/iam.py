"""Generate the README IAM reference from offline Terraform tests. Run from the module root."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile


def states(directory):
    # The verbose stream includes provider schemas. Keep only the resources from each test.
    result = {}
    with tempfile.TemporaryFile() as log:
        run = subprocess.run(
            ["terraform", "test", f"-test-directory={directory}", "-verbose", "-json"],
            stdout=log, check=False,
        )
        log.seek(0)
        for line in log:
            event = json.loads(line)
            if event["type"] == "diagnostic" and event["diagnostic"]["severity"] == "error":
                raise SystemExit(event["@message"] + "\n" + event["diagnostic"]["detail"])
            if event["type"] == "test_state":
                resources = event["test_state"]["root_module"]["resources"]
                result[event["@testrun"]] = {r["address"]: r["values"] for r in resources}
    run.check_returncode()
    return result


def section(label, data):
    return f"#### {label}\n\n```json\n{json.dumps(data, indent=2, sort_keys=True)}\n```"


def details(title, blocks):
    body = "\n\n".join(blocks)
    return f"<details>\n<summary>{title}</summary>\n\n{body}\n\n</details>"


def documents(resources):
    """Resolve mock role IDs back to their real Terraform names."""
    roles = {v["id"]: v["name"] for k, v in resources.items() if k.startswith("aws_iam_role.")}
    docs = {}
    access = {}
    for address, v in sorted(resources.items()):
        kind = address.split(".")[0]
        if kind == "aws_iam_role":
            docs[f"{v['name']} · trust policy"] = json.loads(v["assume_role_policy"])
            if v["permissions_boundary"]:
                access.setdefault("Permissions boundaries", {})[v["name"]] = v["permissions_boundary"]
        elif kind == "aws_iam_role_policy":
            role = roles[v["role"]]
            docs[f"{role} · {v['name']}"] = json.loads(v["policy"])
        elif kind == "aws_iam_policy":
            docs[f"{v['name']} · permissions boundary"] = json.loads(v["policy"])
        elif kind == "aws_iam_role_policy_attachment":
            access.setdefault("AWS-managed policies", {}).setdefault(v["role"], []).append(v["policy_arn"])
        elif kind in FIELDS:
            access[address] = {k: v[k] for k in FIELDS[kind] if v[k] is not None}
        elif kind.startswith(("aws_iam_", "aws_eks_access_")) or kind.endswith("_policy"):
            raise ValueError(f"Add {address} to the IAM reference")
    return access, docs


FIELDS = {
    "aws_iam_instance_profile": ("name", "role"),
    "aws_iam_service_linked_role": ("aws_service_name",),
    "aws_iam_openid_connect_provider": ("url", "client_id_list"),
    "aws_eks_access_entry": ("cluster_name", "principal_arn", "type", "kubernetes_groups"),
    "aws_eks_access_policy_association": ("principal_arn", "policy_arn", "access_scope"),
}


def changes(defaults, variant):
    """Show new policies in full. For changed policies, group statements by Sid."""
    if defaults.keys() - variant.keys():
        raise ValueError("An option removed a policy. Document the removal.")
    for label, policy in variant.items():
        if label not in defaults:
            yield section(label, policy)
        elif policy != defaults[label]:
            before, after = defaults[label]["Statement"], policy["Statement"]
            if policy["Version"] != defaults[label]["Version"]:
                raise ValueError(f"Unexpected policy version change for {label}")
            removed = [s["Sid"] for s in before if s not in after]
            added = [s for s in after if s not in before]
            if removed:
                yield f"From **{label}**, remove " + ", ".join(f"`{sid}`" for sid in removed) + "."
            if added:
                yield section(f"{label} · add these statements", added)


def render():
    # Reuse the provider and all resource overrides. Never read a deployment state file.
    fixture, separator, _ = Path("tests/permissions.tftest.hcl").read_text().partition('\nrun "')
    if not separator:
        raise ValueError("Missing offline test fixture")
    with tempfile.TemporaryDirectory(dir=".terraform") as directory:
        tests = Path("tools/iam-runs.hcl").read_text()
        (Path(directory) / "iam.tftest.hcl").write_text(fixture + "\n" + tests)
        runs = states(os.path.relpath(directory))

    access, policies = documents(runs.pop("defaults"))
    blocks = [
        details("Role assignments, AWS-managed policies and EKS access", [
            "The deploy role has cluster administrator access. The permissions boundary limits "
            "the node and pod roles. AWS maintains the policies listed by ARN.",
            section("Role and cluster configuration", access),
        ]),
    ]
    groups = {"Trust policies": [], "Inline policies": [], "Permissions boundary": []}
    for label, policy in policies.items():
        if label.endswith(" · trust policy"):
            group = "Trust policies"
        elif label.endswith(" · permissions boundary"):
            group = "Permissions boundary"
        else:
            group = "Inline policies"
        groups[group].append(section(label, policy))
    blocks.extend(details(title, docs) for title, docs in groups.items())
    options = {
        "customer_nodes": "Customer-managed node groups (artie_can_create_nodegroups = false)",
        "privatelink": "PrivateLink (enable_privatelink = true)",
        "redshift": "Redshift staging (enable_redshift_staging = true)",
        "disks": "Customer-managed disk key (ebs_kms_key_arn)",
        "images": "Private container images (image_repositories)",
        "claim_check": "Claim check buckets (claim_check_buckets)",
        "node_ssm": "Systems Manager on the nodes (enable_node_ssm)",
    }
    # Options that attach AWS-managed policies. Their full role configuration is shown.
    changes_access = {"node_ssm"}
    for key, title in options.items():
        other_access, other_docs = documents(runs[key])
        delta = []
        if other_access != access:
            if key not in changes_access:
                raise ValueError(f"Review role assignments for {key}")
            delta.append(section("Role and cluster configuration", other_access))
        delta += changes(policies, other_docs)
        if not delta:
            raise ValueError(f"Expected different permissions for {key}")
        blocks.append(details("Optional · " + title, [f"**{title}**", *delta]))
    return "\n\n".join(blocks)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="fail if README.md is stale")
    args = parser.parse_args()
    readme = Path("README.md")
    original = readme.read_text()
    start, end = "<!-- BEGIN GENERATED IAM -->", "<!-- END GENERATED IAM -->"
    if original.count(start) != 1 or original.count(end) != 1 or original.index(start) > original.index(end):
        raise SystemExit("Expected one pair of IAM markers in README.md")
    prefix, _, rest = original.partition(start)
    updated = prefix + start + "\n\n" + render() + "\n\n" + end + rest.partition(end)[2]
    if updated != original:
        if args.check:
            raise SystemExit("IAM reference is stale. Run python3 tools/iam.py and commit README.md.")
        readme.write_text(updated)


if __name__ == "__main__":
    main()
