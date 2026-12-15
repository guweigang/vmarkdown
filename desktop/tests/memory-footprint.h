#include <mach/mach.h>
#include <malloc/malloc.h>

static inline size_t vmd_test_footprint(void) {
	task_vm_info_data_t info = {0};
	mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
	if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) != KERN_SUCCESS) {
		return 0;
	}
	return info.phys_footprint;
}

static inline size_t vmd_test_malloc_live(void) {
	malloc_statistics_t statistics = {0};
	malloc_zone_statistics(NULL, &statistics);
	return statistics.size_in_use;
}
