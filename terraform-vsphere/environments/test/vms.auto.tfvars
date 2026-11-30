vms = {
  "test-web-01" = {
    guest_type = "linux"
    num_cpus   = 2
    memory_mb  = 4096
    networks   = [{ ipv4_address = "10.20.10.21" }]
  }

  "test-win22-01" = {
    guest_type      = "windows"
    num_cpus        = 4
    memory_mb       = 8192
    os_disk_size_gb = 100
    networks        = [{ ipv4_address = "10.20.10.31" }]
    additional_disks = [
      { label = "data-disk-1", size_gb = 200, unit_number = 1 },
    ]
  }
}
