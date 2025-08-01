terraform {
  required_version = ">= 1.9.0"
  required_providers {
    ibm = {
      source  = "IBM-Cloud/ibm"
      version = "1.80.3"
    }
    time = {
      source  = "hashicorp/time"
      version = ">= 0.9.1, < 1.0.0"
    }
  }
}


variable "ibmcloud_api_key" {
  description = "APIkey that's associated with the account to provision resources to"
  type        = string
  sensitive   = true
}

provider "ibm" {
  ibmcloud_api_key = var.ibmcloud_api_key
  region           = "us-south"
}

module "resource_group" {
  source  = "terraform-ibm-modules/resource-group/ibm"
  version = "1.2.0"
  resource_group_name          = "Hub-And-Spoke-RG"
}

module "hub_vpc" {
  source            = "terraform-ibm-modules/landing-zone-vpc/ibm"
  version           = "7.25.2"
  resource_group_id = module.resource_group.resource_group_id
  region            = "us-south"
  name              = "txc-hub-vpc"
  enable_hub        = true
  dns_zone_name     = "txc-hns.com"
  resolver_type     = "system"
  subnets           = {
    zone-1 = [
      {
        name           = "subnet-a"
        cidr           = "10.10.10.0/24"
        public_gateway = true
        acl_name       = "vpc-acl"
      }
    ],
    zone-2 = [
      {
        name           = "subnet-b"
        cidr           = "10.20.10.0/24"
        public_gateway = false
        acl_name       = "vpc-acl"
      }
    ],
    zone-3 = [
      {
        name           = "subnet-c"
        cidr           = "10.30.10.0/24"
        public_gateway = false
        acl_name       = "vpc-acl"
      }
    ]
  }
}

resource "time_sleep" "delay_between_hub_spoke" {
  depends_on       = [module.hub_vpc]
  create_duration  = "30s"
  destroy_duration = "60s"
}

data "ibm_iam_account_settings" "iam_account_settings" {}

variable "update_delegated_resolver" {
  description = "If set to true, and if the vpc is configured to be a spoke for DNS resolution, then the spoke VPC resolver will be updated to a delegated resolver."
  type        = bool
  default     = false
}

module "spoke_vpc" {
  depends_on                = [time_sleep.delay_between_hub_spoke]
  source                    = "git::https://github.com/terraform-ibm-modules/terraform-ibm-landing-zone-vpc.git?ref=conditional-dns-resolution-binding"
#  source                    = "terraform-ibm-modules/landing-zone-vpc/ibm"
#  version                   = "7.25.2"
  resource_group_id         = module.resource_group.resource_group_id
  region                    = "us-south"
  name                      = "txc-spoke-vpc"
  hub_account_id            = data.ibm_iam_account_settings.iam_account_settings.account_id
  hub_vpc_crn               = module.hub_vpc.vpc_crn
  enable_hub_vpc_crn        = true
  update_delegated_resolver = var.update_delegated_resolver
  subnets = {
    zone-1 = [
      {
        name           = "subnet-a"
        cidr           = "10.40.10.0/24"
        public_gateway = false
        acl_name       = "vpc-acl"
      }
    ],
    zone-2 = [
      {
        name           = "subnet-b"
        cidr           = "10.50.10.0/24"
        public_gateway = false
        acl_name       = "vpc-acl"
      }
    ],
    zone-3 = [
      {
        name           = "subnet-c"
        cidr           = "10.60.10.0/24"
        public_gateway = false
        acl_name       = "vpc-acl"
      }
    ]
  }
}

module "tg_gateway_connection" {
  source                    = "terraform-ibm-modules/transit-gateway/ibm"
  version                   = "2.5.1"
  transit_gateway_name      = "txc-tg"
  region                    = "us-south"
  global_routing            = false
  resource_group_id         = module.resource_group.resource_group_id
  vpc_connections           = [{ vpc_crn = module.hub_vpc.vpc_crn }, { vpc_crn = module.spoke_vpc.vpc_crn }]
  classic_connections_count = 0
}

