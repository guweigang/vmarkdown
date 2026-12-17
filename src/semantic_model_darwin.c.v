module vmarkdown

import os

#include <CommonCrypto/CommonDigest.h>

@[typedef]
struct C.CC_SHA256_CTX {}

fn C.CC_SHA256_Init(&C.CC_SHA256_CTX) int
fn C.CC_SHA256_Update(&C.CC_SHA256_CTX, voidptr, u32) int
fn C.CC_SHA256_Final(&u8, &C.CC_SHA256_CTX) int

@[manualfree]
fn semantic_model_fingerprint_macos(path string) !string {
	mut file := os.open(path)!
	defer { file.close() }
	mut context := C.CC_SHA256_CTX{}
	if C.CC_SHA256_Init(&context) != 1 {
		return error('could not initialize model fingerprint')
	}
	mut buffer := []u8{len: 256 * 1024}
	defer {
		unsafe { buffer.free() }
	}
	for {
		count := file.read(mut buffer) or {
			if err is os.Eof {
				break
			}
			return err
		}
		if C.CC_SHA256_Update(&context, buffer.data, u32(count)) != 1 {
			return error('could not update model fingerprint')
		}
	}
	mut digest := [32]u8{}
	if C.CC_SHA256_Final(&digest[0], &context) != 1 {
		return error('could not finalize model fingerprint')
	}
	return digest[..].hex()
}
