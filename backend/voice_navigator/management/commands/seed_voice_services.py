from django.core.management.base import BaseCommand
from django.utils import timezone

from voice_navigator.models import ApprovedCitizenService
from voice_navigator.seed_data import STARTER_APPROVED_SERVICES, VERIFICATION_DATE


class Command(BaseCommand):
    help = "Seeds verified organizer-approved Citizen Voice Service Navigator workflows safely (idempotent)."

    def handle(self, *args, **options):
        now = timezone.now()
        created_count = 0
        updated_count = 0

        for item in STARTER_APPROVED_SERVICES:
            defaults = dict(item)
            defaults.update({
                "status": "published",
                "verification_status": "verified",
                "verified_at": VERIFICATION_DATE,
                "submitted_by": "organizer_verified_seed",
                "reviewed_by": "legal_admin",
                "published_by": "legal_admin",
                "published_at": now,
                "audit_log": [{
                    "action": "verified_and_published_seed",
                    "by": "legal_admin",
                    "verified_date": VERIFICATION_DATE.isoformat(),
                    "timestamp": now.isoformat(),
                }],
            })
            obj, created = ApprovedCitizenService.objects.update_or_create(
                service_key=item["service_key"],
                defaults=defaults,
            )
            if created:
                created_count += 1
            else:
                updated_count += 1

        self.stdout.write(
            self.style.SUCCESS(
                f"Citizen Voice Navigator seed complete: {created_count} created, {updated_count} updated."
            )
        )
