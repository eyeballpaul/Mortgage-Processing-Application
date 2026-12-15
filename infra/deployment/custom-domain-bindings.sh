#!/usr/bin/env bash

# Preserve the writable domain fields when a Container App is redeployed.
custom_domain_bindings() {
  jq -ce '
    if (.properties.configuration.ingress | type) != "object" then
      error("Container App ingress is missing")
    else
      (.properties.configuration.ingress.customDomains // []) |
      if type != "array" then error("Invalid custom domain list")
      elif all(.[];
        (.name | type == "string" and length > 0) and
        (.bindingType == "Disabled" or .bindingType == "SniEnabled" or .bindingType == "Auto") and
        ((.certificateId == null) or (.certificateId | type == "string")) and
        (if .bindingType == "SniEnabled" then (.certificateId | type == "string" and length > 0) else true end)
      ) then map({name, bindingType} + (if .certificateId == null or .certificateId == "" then {} else {certificateId} end))
      else error("Invalid custom domain binding") end
    end
  '
}
