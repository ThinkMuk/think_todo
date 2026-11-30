"""결정적 id (계약 3장). 표준 라이브러리 uuid의 UUIDv5를 계약 네임스페이스로 감싼다."""
import uuid

# 계약 3장: 세 구현(서버, 앱, 이전 스크립트)이 같은 값을 낸다.
NAMESPACE = "4a8a90ee-3372-595a-9127-3a071a77329e"
_NAMESPACE_UUID = uuid.UUID(NAMESPACE)


def uuid5_str(name):
    """이름(UTF-8)으로 만든 소문자 UUIDv5 문자열."""
    return str(uuid.uuid5(_NAMESPACE_UUID, name)).lower()


def todomate_id(doc_id):
    """todo mate 문서 id(경로의 마지막 조각)에서 만든 레코드 id."""
    return uuid5_str("todomate:" + doc_id)
