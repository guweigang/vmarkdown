module main

struct CacheBudgetEntry {
	key   string
	bytes int
}

// Access and eviction are deliberately bounded by the configured entry count.
struct CacheBudget {
mut:
	order []CacheBudgetEntry
	bytes int
}

fn (mut cache CacheBudget) touch(key string, bytes int, max_entries int, max_bytes int) []string {
	for i, entry in cache.order {
		if entry.key == key {
			cache.bytes -= entry.bytes
			cache.order.delete(i)
			break
		}
	}
	cache.order << CacheBudgetEntry{key, bytes}
	cache.bytes += bytes
	mut removed := []string{}
	for cache.order.len > max_entries || cache.bytes > max_bytes {
		old := cache.order[0]
		cache.order.delete(0)
		cache.bytes -= old.bytes
		removed << old.key
	}
	return removed
}
