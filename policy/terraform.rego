package main

deny contains msg if {
	some resource in object.get(input, "resource_changes", [])
	resource.type == "google_storage_bucket"
	resource.change.after != null
	object.get(resource.change.after, "uniform_bucket_level_access", false) != true
	msg := sprintf("%s must enable uniform bucket-level access", [resource.address])
}

deny contains msg if {
	some resource in object.get(input, "resource_changes", [])
	resource.type == "google_storage_bucket"
	resource.change.after != null
	object.get(resource.change.after, "public_access_prevention", "") != "enforced"
	msg := sprintf("%s must enforce public access prevention", [resource.address])
}

deny contains msg if {
	some resource in object.get(input, "resource_changes", [])
	resource.type == "google_storage_bucket"
	resource.change.after != null
	not versioning_enabled(resource.change.after)
	msg := sprintf("%s must enable object versioning", [resource.address])
}

deny contains msg if {
	some resource in object.get(input, "resource_changes", [])
	resource.type == "google_storage_bucket"
	resource.change.after != null
	labels := object.get(resource.change.after, "labels", {})
	object.get(labels, "environment", "") == "prod"
	object.get(resource.change.after, "force_destroy", false) == true
	msg := sprintf("%s must not allow force_destroy in production", [resource.address])
}

versioning_enabled(bucket) if {
	some versioning in object.get(bucket, "versioning", [])
	object.get(versioning, "enabled", false) == true
}
