# Runs offline against a mocked AWS provider: checks that the node groups and
# add-ons take their versions from the control plane and that an AMI release
# pin matches it, not what EKS does with them.

mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "111111111111" }
  }
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
  mock_data "aws_region" {
    defaults = { region = "me-central-1" }
  }
  mock_data "aws_default_tags" {
    defaults = { tags = {} }
  }
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{}" }
  }
  mock_data "aws_eks_addon_version" {
    defaults = { version = "v1.0.0-eksbuild.1" }
  }
}

override_data {
  target = data.aws_eks_addon_version.this["kube-proxy"]
  values = { version = "v1.35.0-eksbuild.2" }
}

override_data {
  target = data.aws_eks_addon_version.this["coredns"]
  values = { version = "v1.12.4-eksbuild.1" }
}

variables {
  name               = "ledgerflow-test"
  kubernetes_version = "1.35"
  subnet_ids         = ["subnet-00000000000000001", "subnet-00000000000000002"]

  node_groups = {
    general = {
      instance_types = ["m6i.large"]
      min_size       = 2
      max_size       = 4
      desired_size   = 2
    }
  }
}

run "nodes_follow_the_control_plane" {
  command = plan

  assert {
    condition     = aws_eks_node_group.this["general"].version == aws_eks_cluster.this.version
    error_message = "Node groups should run the control plane's Kubernetes version."
  }
}

run "addons_use_the_default_for_the_cluster_minor" {
  command = plan

  assert {
    condition = alltrue([
      for name, v in data.aws_eks_addon_version.this : v.kubernetes_version == "1.35" && !v.most_recent
    ])
    error_message = "Add-on versions should be looked up as the default for the cluster's minor."
  }

  assert {
    condition     = aws_eks_addon.kube_proxy.addon_version == "v1.35.0-eksbuild.2"
    error_message = "kube-proxy should be pinned to the looked-up version."
  }

  assert {
    condition     = aws_eks_addon.coredns.addon_version == "v1.12.4-eksbuild.1"
    error_message = "CoreDNS should be pinned to the looked-up version."
  }
}

run "release_pins_every_group" {
  command = plan

  variables {
    node_release_version = "1.35.2-20261210"
  }

  assert {
    condition     = aws_eks_node_group.this["general"].release_version == "1.35.2-20261210"
    error_message = "node_release_version should reach the node groups."
  }
}

run "release_for_another_minor" {
  command = plan

  variables {
    node_release_version = "1.34.6-20261210"
  }

  expect_failures = [var.node_release_version]
}
