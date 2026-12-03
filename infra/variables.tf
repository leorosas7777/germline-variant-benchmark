variable "region" {
  description = "AWS region allowed by the organization"
  type        = string
  default     = "us-east-2"
}

variable "project" {
  description = "Prefix for every resource name"
  type        = string
  default     = "germline-vb"
}

variable "work_retention_days" {
  description = "Days before objects under work/ expire"
  type        = number
  default     = 7
}

variable "max_vcpus" {
  description = "Max concurrent vCPUs (caps hourly spend; account On-Demand quota is 64)"
  type        = number
  default     = 32
}

variable "compute_type" {
  description = "EC2 = On-Demand. SPOT is denied by an SCP in this account"
  type        = string
  default     = "EC2"
}

variable "instance_types" {
  description = "x86 instance types Batch may launch (report image is amd64 only)"
  type        = list(string)
  default     = ["m6i.xlarge", "m6i.2xlarge", "m6i.4xlarge", "r6i.xlarge", "r6i.2xlarge", "r6i.4xlarge"]
}

variable "root_volume_gb" {
  description = "Root disk size per Batch host (GB), used only with the launch template"
  type        = number
  default     = 100
}

variable "use_launch_template" {
  description = "Attach a launch template with a larger root disk (may be blocked by an SCP)"
  type        = bool
  default     = true
}
