module vmarkdown

// Each cache has a byte budget and a FIFO eviction order. The byte estimate
// includes keys and entry overhead, so short or empty entries are bounded too.
struct PreviewCacheEntry[T] {
	value T
	bytes int
}

struct PreviewCache[T] {
	budget int
mut:
	entries map[string]PreviewCacheEntry[T]
	order   []string
	first   int
	bytes   int
}

fn (mut cache PreviewCache[T]) add(key string, value T, value_bytes int) {
	bytes := key.len + value_bytes + 96
	if bytes > cache.budget || key in cache.entries {
		return
	}
	for cache.bytes + bytes > cache.budget {
		oldest := cache.order[cache.first]
		cache.bytes -= cache.entries[oldest].bytes
		cache.entries.delete(oldest)
		cache.order[cache.first] = ''
		cache.first++
	}
	if cache.first >= 128 && cache.first * 2 >= cache.order.len {
		cache.order = cache.order[cache.first..].clone()
		cache.first = 0
	}
	cache.entries[key] = PreviewCacheEntry[T]{ value: value, bytes: bytes }
	cache.order << key
	cache.bytes += bytes
}

const preview_block_cache_budget = 1024 * 1024

struct PreviewRenderCache {
mut:
	width      int
	mode       PreviewMode
	spoilers   bool
	anchors    PreviewCache[string]
	columns    PreviewCache[PreviewLineSource]
	paragraphs PreviewCache[string]
}

fn (mut cache PreviewRenderCache) prepare(mode PreviewMode, width int, spoilers bool) {
	if cache.mode == mode && cache.width == width && cache.spoilers == spoilers {
		return
	}
	if cache.mode != mode || cache.width == 0 {
		cache.columns = PreviewCache[PreviewLineSource]{ budget: 2 * preview_block_cache_budget }
	}
	if cache.width != width {
		cache.paragraphs = PreviewCache[string]{ budget: preview_block_cache_budget }
	}
	cache.anchors = PreviewCache[string]{ budget: preview_block_cache_budget }
	cache.mode = mode
	cache.width = width
	cache.spoilers = spoilers
}
