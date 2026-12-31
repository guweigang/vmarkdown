module main

import os
import rand

fn test_version_identity_and_archives() ! {
	dir := os.join_path(os.temp_dir(), rand.uuid_v4())
	defer { os.rmdir_all(dir) or {} }
	id := rand.uuid_v4()
	a := NativeBook{ text: '报价 1200 元', round_id: id }
	b := NativeBook{ text: '报价 1300 元', round_id: id }
	c := NativeBook{ text: b.text, round_id: rand.uuid_v4() }
	assert version_key(b) != version_key(c)
	assert version_key(native_decode(b.encode()!)!) == version_key(b)
	assert version_home(dir, id) != version_home(dir, c.round_id)
	share := version_add(dir, '分享', id, '第一轮', '', a.encode()!)!
	incoming := version_add(dir, '回传', id, '财务', version_key(b), b.encode()!)!
	version_add(dir, '回传', c.round_id, '法务', version_key(c), c.encode()!)!
	if _ := version_add(dir, '回传', id, '重命名', version_key(b), b.encode()!) {
		assert false
	}
	assert version_events(dir)!.len == 3
	assert version_read(dir, share)! == a
	assert version_read(dir, incoming)! == b
	assert version_diff(a, b)!.contains('1300')
	if _ := version_base(dir, id, rand.uuid_v4(), version_events(dir)!) {
		assert false
	}
	os.write_file_array(version_file(dir, incoming.digest)!, c.encode()!)!
	if _ := version_read(dir, incoming) {
		assert false
	}
}

fn test_version_late_review() ! {
	base := NativeBook{ text: '采购报告\n合同 1200\n', round_id: rand.uuid_v4() }
	local := NativeBook{ text: '本地采购报告\n合同 1250\n' }
	late := NativeBook{ text: '采购报告\n合同 1300\n回传补充\n', round_id: base.round_id }
	items := native_items(base, local, late)!
	assert items.any(it.row.conflict && !it.row.safe)
	result := native_result(local, late, items, items.map(if it.row.safe { 1 } else { 2 }))!
	assert result.text.contains('合同 1250')
	assert result.text.starts_with('本地采购报告')
	assert !result.text.contains('1300')
}
