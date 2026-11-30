package com.thinktodo.sync;

import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.LocalDate;
import java.util.UUID;

/**
 * 계약 3장 결정적 id(UUID v5). {@link UUID#nameUUIDFromBytes}는 v3(MD5)이라 쓸 수 없어서 SHA-1로 직접 만든다.
 */
public final class DeterministicIds {

	private static final UUID NAMESPACE = UUID.fromString("4a8a90ee-3372-595a-9127-3a071a77329e");

	private DeterministicIds() {
	}

	/** 루틴에서 만든 Todo의 id. 날짜는 처음 후보 날짜다. */
	public static UUID routineTodo(UUID routineId, LocalDate date) {
		return v5("todo:" + routineId + ":" + date);
	}

	public static UUID routineSkip(UUID routineId, LocalDate date) {
		return v5("skip:" + routineId + ":" + date);
	}

	private static UUID v5(String name) {
		MessageDigest sha1;
		try {
			sha1 = MessageDigest.getInstance("SHA-1");
		}
		catch (NoSuchAlgorithmException e) {
			throw new IllegalStateException("SHA-1을 쓸 수 없다", e);
		}
		sha1.update(ByteBuffer.allocate(16)
				.putLong(NAMESPACE.getMostSignificantBits())
				.putLong(NAMESPACE.getLeastSignificantBits())
				.array());
		sha1.update(name.getBytes(StandardCharsets.UTF_8));
		byte[] hash = sha1.digest();
		hash[6] = (byte) ((hash[6] & 0x0f) | 0x50); // 버전 5
		hash[8] = (byte) ((hash[8] & 0x3f) | 0x80); // RFC 4122 변종
		ByteBuffer buffer = ByteBuffer.wrap(hash);
		return new UUID(buffer.getLong(), buffer.getLong());
	}

}
