def may_sign_in(user, now):
	if user.failed_attempts < 5:
		return True
	return (now - user.last_attempt).total_seconds() >= 900


def can_manage_orders(user):
	return user.role in {"admin", "support"}
