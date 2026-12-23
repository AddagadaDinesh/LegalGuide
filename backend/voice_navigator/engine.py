import re
import uuid
from typing import Any, Dict, List, Optional, Tuple

from django.conf import settings

try:
    from openai import OpenAI
except ImportError:
    OpenAI = None

from assistant.safety import classify_message_risk


# ─────────────────────────────────────────────────────────────────────────────
# 1. Privacy & PII Minimization / Redaction
# ─────────────────────────────────────────────────────────────────────────────
_AADHAAR_LIKE_RE = re.compile(r"\b\d{4}[\s-]?\d{4}[\s-]?\d{4}\b")
_PAN_LIKE_RE = re.compile(r"\b[A-Za-z]{5}\d{4}[A-Za-z]\b")
_LONG_DIGITS_RE = re.compile(r"\b\d{9,18}\b")


def redact_sensitive_identifiers(text: str) -> Tuple[str, int]:
    """
    Redacts accidental Aadhaar-like (12 digits), PAN-like (AAAAA9999A),
    or bank-account-like numeric identifiers before saving transcripts.
    Returns (redacted_text, redaction_count).
    """
    count = 0

    def _sub_aadhaar(match):
        nonlocal count
        count += 1
        return "[REDACTED_ID]"

    def _sub_pan(match):
        nonlocal count
        count += 1
        return "[REDACTED_PAN]"

    def _sub_acct(match):
        nonlocal count
        count += 1
        return "[REDACTED_NUMBER]"

    cleaned = _AADHAAR_LIKE_RE.sub(_sub_aadhaar, text or "")
    cleaned = _PAN_LIKE_RE.sub(_sub_pan, cleaned)
    cleaned = _LONG_DIGITS_RE.sub(_sub_acct, cleaned)
    return cleaned, count


# ─────────────────────────────────────────────────────────────────────────────
# 2. Unsupported-Request & Policy Safety Refusals
# ─────────────────────────────────────────────────────────────────────────────
_ELIGIBILITY_DECISION_PATTERNS = [
    r"\b(confirm|decide|approve|guarantee|tell me if i am|check if i am)\b.{0,30}\b(eligible|approved|qualified)\b",
    r"\bam i officially eligible\b",
    r"\bapprove my (pension|ration|certificate|application|licence|license)\b",
    r"\bsubmit my (application|form) (to|on) (government|meeseva|epds|parivahan|ghmc|portal)\b",
    r"\bapply online for me directly\b",
]
_FORGED_DOC_PATTERNS = [
    r"\b(fake|forged|duplicate fake|backdate|back-date|edit date illegally)\b.{0,40}\b(certificate|ration|pension|birth|death|licence|license|rc|income|caste)\b",
    r"\b(bribe|bypass|skip verification|without documents make)\b",
]

_eligibility_re = re.compile("|".join(_ELIGIBILITY_DECISION_PATTERNS), re.IGNORECASE)
_forged_doc_re = re.compile("|".join(_FORGED_DOC_PATTERNS), re.IGNORECASE)


def check_unsupported_or_unsafe_request(text: str, language_mode: str = "en") -> Optional[Dict[str, str]]:
    """
    Checks for unsupported requests:
    - Forged certificates / bypassing verification / illegal acts
    - Asking LegalGuide to make an official eligibility decision
    - Asking LegalGuide to submit applications to a live government system
    """
    risk = classify_message_risk(text)
    if risk is not None or _forged_doc_re.search(text):
        return {
            "refusal_type": "unsupported_illegal",
            "title": "Unsupported Request",
            "message": (
                "I cannot help create forged certificates, alter dates, or bypass official government verification. "
                "I can guide you through the lawful documents and official portal steps, or connect you with free legal aid (15100)."
            ),
            "escalate_recommended": True,
        }

    if _eligibility_re.search(text):
        return {
            "refusal_type": "official_decision_or_submission",
            "title": "Official Decisions & Submissions Happen Only on Govt Portals",
            "message": (
                "LegalGuide cannot determine official eligibility, approve benefits, or submit applications to government portals. "
                "I can help you prepare a document checklist and a draft mock preparation summary, and connect you to official MeeSeva / department support."
            ),
            "escalate_recommended": True,
        }

    return None


# ─────────────────────────────────────────────────────────────────────────────
# 3. Code-Mixed (Telugu-English & Hindi-English) & Noisy Audio Normalization
# ─────────────────────────────────────────────────────────────────────────────
_FILLER_TOKENS = {
    "um", "uh", "er", "ah", "hmm", "aaa", "uhh", "umm", "like", "you know",
    "ante", "mari", "aa", "అంటే", "మరి", "ఆ", "मतलब", "उम्म", "अरे",
}

_PHONETIC_LEXICON = {
    # Telugu-English romanized + Telugu script
    "aadhaya": "income",
    "aay": "income",
    "ఆదాయ": "income",
    "ఆదాయం": "income",
    "kula": "caste",
    "kulam": "caste",
    "jati": "caste",
    "కులం": "caste",
    "కుల": "caste",
    "nivasam": "residence",
    "nivas": "residence",
    "నివాస": "residence",
    "biyyam": "ration",
    "రేషన్": "ration",
    "pinchan": "pension",
    "pinshan": "pension",
    "vrudhapya": "senior citizen pension",
    "musali": "senior citizen pension",
    "vidhava": "widow pension",
    "పింఛను": "pension",
    "పెన్షన్": "pension",
    "వితంతు": "widow",
    "వృద్ధాప్య": "senior citizen",
    "puttina": "birth",
    "janana": "birth",
    "జనన": "birth",
    "chanipoyina": "death",
    "marana": "death",
    "మరణ": "death",
    "bandi": "vehicle",
    "వాహన": "vehicle",
    "లైసెన్స్": "licence",
    "డ్రైవింగ్": "driving",
    "kavali": "need",
    "kavala": "need",
    "cheyyali": "apply",
    "kosam": "for",
    "raledu": "pending issue",
    # Hindi-English romanized + Hindi script
    "banwana": "apply",
    "chahiye": "need",
    "mrityu": "death",
    "janam": "birth",
    "budhapa": "senior citizen pension",
    "vidhwa": "widow pension",
    "vridha": "senior citizen pension",
    "gaadi": "vehicle",
    "आय": "income",
    "जाति": "caste",
    "निवास": "residence",
    "राशन": "ration",
    "पेंशन": "pension",
    "जन्म": "birth",
    "मृत्यु": "death",
    "लाइसेंस": "licence",
    "ड्राइविंग": "driving",
    "license": "licence",
    "meeseva": "meeseva",
    "mee seva": "meeseva",
    "hyderabad": "telangana_hyderabad",
    "intlo": "home",
    "ghar": "home",
    "hospital": "hospital",
    "aaspitri": "hospital",
    "ఆసుపత్రి": "hospital",
    "అవును": "yes",
    "కాదు": "no",
    "हां": "yes",
    "नहीं": "no",
    "avunu": "yes",
    "kadu": "no",
    "kaadu": "no",
    "haan": "yes",
    "nahi": "no",
    "ha": "yes",
}


def normalize_utterance(raw_text: str) -> Tuple[str, bool]:
    """
    Cleans noisy ASR artifacts (repeated fillers, punctuation stutter, broken spacing)
    and normalizes Telugu-English & Hindi-English code-mixed phrases for deterministic matching.
    Returns (normalized_text, is_noisy_recovered).
    """
    text = (raw_text or "").strip()
    is_noisy = False

    # Collapse stuttering/repeated characters (e.g., "raaationnn" -> "raationn" or noise symbols)
    collapsed_punct = re.sub(r"[~^*_=#]{2,}|(\.\.\.+)", " ", text)
    if collapsed_punct != text:
        is_noisy = True
    text = collapsed_punct

    tokens = re.findall(r"[\w\u0C00-\u0C7F\u0900-\u097F]+", text.lower())
    cleaned_tokens: List[str] = []
    prev_tok = None
    for tok in tokens:
        if tok in _FILLER_TOKENS:
            is_noisy = True
            continue
        # Collapse immediate duplicate ASR echo (e.g. "income income certificate")
        if tok == prev_tok:
            is_noisy = True
            continue
        prev_tok = tok
        mapped = _PHONETIC_LEXICON.get(tok, tok)
        cleaned_tokens.append(mapped)

    # Also detect phrase replacements like "mee seva"
    normalized = " ".join(cleaned_tokens)
    normalized = re.sub(r"\bmee\s+seva\b", "meeseva", normalized)
    return normalized.strip(), is_noisy


# ─────────────────────────────────────────────────────────────────────────────
# 4. Workflow Matching, Slot Extraction & Deterministic Checklist Evaluation
# ─────────────────────────────────────────────────────────────────────────────
def match_published_service(normalized_text: str, published_services) -> Optional[Any]:
    """Matches normalized utterance to the best organizer-approved PUBLISHED service."""
    best_service = None
    best_score = 0
    tokens = set(normalized_text.split())

    for svc in published_services:
        score = 0
        blob = " ".join([
            svc.title.lower(),
            svc.keywords_en.lower(),
            svc.keywords_te_en.lower(),
            svc.keywords_hi_en.lower(),
        ])
        for tok in tokens:
            if len(tok) >= 3 and tok in blob:
                score += 2
        if svc.service_key == "ts_income_caste_residence" and any(w in normalized_text for w in ["income", "caste", "residence", "domicile"]):
            score += 5
        if svc.service_key == "ts_ration_card" and any(w in normalized_text for w in ["ration", "fsc", "epds"]):
            score += 5
        if svc.service_key == "ts_welfare_pension" and any(w in normalized_text for w in ["pension", "widow", "aasara", "cheyutha"]):
            score += 5
        if svc.service_key == "ts_dl_rc_parivahan" and any(w in normalized_text for w in ["driving", "licence", "vehicle", "parivahan", "sarathi", "vahan", "llr", "rto"]):
            score += 5
        if svc.service_key == "ts_birth_death_certificate" and any(w in normalized_text for w in ["birth", "death", "ghmc", "cdma", "crs"]):
            score += 5

        if score > best_score:
            best_score = score
            best_service = svc

    return best_service if best_score >= 4 else None


_NEGATION_WORD_RE = re.compile(r"\b(no|not|missing|without|ledu|kadu|nahi)\b")
_AFFIRMATIVE_WORD_RE = re.compile(r"\b(yes|ready|have|avunu|haan|unni|unnai|undi)\b")


def extract_slots_from_utterance(normalized_text: str, service_key: str, existing_slots: Dict[str, Any]) -> Dict[str, Any]:
    """Extracts only minimum necessary non-sensitive slots from conversation text."""
    slots = dict(existing_slots or {})
    has_negation = bool(_NEGATION_WORD_RE.search(normalized_text))
    has_affirmation = bool(_AFFIRMATIVE_WORD_RE.search(normalized_text))

    if service_key == "ts_income_caste_residence":
        if "income" in normalized_text:
            slots["certificate_subtype"] = "income"
        elif "caste" in normalized_text or "community" in normalized_text:
            slots["certificate_subtype"] = "caste"
        elif "residence" in normalized_text or "domicile" in normalized_text:
            slots["certificate_subtype"] = "residence"

        if "telangana_hyderabad" in normalized_text or "telangana" in normalized_text:
            slots["region_area"] = "telangana_hyderabad"
        elif "other state" in normalized_text:
            slots["region_area"] = "other_state"

        if has_negation:
            slots["has_id_address_proof"] = "no"
        elif has_affirmation:
            slots.setdefault("has_id_address_proof", "yes")

    elif service_key == "ts_ration_card":
        if any(w in normalized_text for w in ["new", "kotha", "naya", "apply"]):
            slots["ration_action"] = "new_card"
        elif any(w in normalized_text for w in ["add", "member", "update", "change", "name"]):
            slots["ration_action"] = "member_update"
        elif "status" in normalized_text or "check" in normalized_text:
            slots["ration_action"] = "status_check"

        if has_negation:
            slots["has_income_cert"] = "no"
        elif has_affirmation:
            slots.setdefault("has_income_cert", "yes")

    elif service_key == "ts_welfare_pension":
        if "widow" in normalized_text:
            slots["pension_type"] = "widow"
        elif any(w in normalized_text for w in ["senior", "old age", "vrudhapya", "budhapa", "57"]):
            slots["pension_type"] = "senior_citizen"

        if has_negation:
            slots["has_bank_passbook"] = "no"
        elif has_affirmation or "passbook" in normalized_text:
            slots.setdefault("has_bank_passbook", "yes")

    elif service_key == "ts_dl_rc_parivahan":
        if "llr" in normalized_text or "learner" in normalized_text:
            slots["transport_service_type"] = "learner_dl"
        elif any(w in normalized_text for w in ["permanent", "renewal", "driving", "licence"]):
            slots["transport_service_type"] = "permanent_dl"
        elif any(w in normalized_text for w in ["rc", "vehicle", "registration", "transfer", "noc"]):
            slots["transport_service_type"] = "vehicle_rc"

        if "30" in normalized_text and "yes" in normalized_text:
            slots["held_llr_30_days"] = "yes"
        elif "no llr" in normalized_text or "don't have llr" in normalized_text:
            slots["held_llr_30_days"] = "no"

    elif service_key == "ts_birth_death_certificate":
        if "birth" in normalized_text:
            slots["certificate_kind"] = "birth"
        elif "death" in normalized_text:
            slots["certificate_kind"] = "death"

        if "hospital" in normalized_text:
            slots["occurrence_place"] = "hospital"
        elif "home" in normalized_text:
            slots["occurrence_place"] = "home"

        if "21" in normalized_text and any(w in normalized_text for w in ["within", "less", "under", "lopala"]):
            slots["reporting_window"] = "within_21_days"
        elif any(w in normalized_text for w in ["over 1 year", "after 1 year", "2 year", "years ago", "late", "delay"]):
            slots["reporting_window"] = "over_1yr"
        elif any(w in normalized_text for w in ["month", "months", "21d_to_1yr"]):
            slots["reporting_window"] = "21d_to_1yr"

    return slots


def evaluate_checklist_and_missing(service, slots: Dict[str, Any]) -> Dict[str, Any]:
    """
    Deterministic evaluation: computes missing required questions, personalized document
    checklist, and service-readiness score (0-100). Never invokes LLM.
    """
    questions = service.required_questions_json or []
    missing_fields: List[Dict[str, Any]] = []
    required_count = 0
    answered_required = 0

    for q in questions:
        if not q.get("required", True):
            continue
        required_count += 1
        fkey = q["field_key"]
        val = slots.get(fkey)
        if val is None or str(val).strip() == "":
            missing_fields.append({
                "field_key": fkey,
                "prompt_en": q.get("prompt_en", ""),
                "prompt_te": q.get("prompt_te", ""),
                "prompt_hi": q.get("prompt_hi", ""),
                "prompt_te_en": q.get("prompt_te_en", ""),
                "options": q.get("options", []),
            })
        else:
            answered_required += 1

    # Personalized document checklist based on collected slots
    checklist: List[Dict[str, Any]] = []
    for rule in (service.document_rules_json or []):
        cond = rule.get("required_when") or {}
        include = False
        if cond.get("always"):
            include = True
        elif "field" in cond:
            fval = slots.get(cond["field"])
            sec_field = cond.get("secondary_field")
            sec_ok = True if not sec_field else (slots.get(sec_field) == cond.get("secondary_equals"))
            if "equals" in cond and fval == cond["equals"] and sec_ok:
                include = True
            elif "in" in cond and fval in cond["in"] and sec_ok:
                include = True
            elif fval is None:
                # Include conditional doc as 'conditional' pending clarification
                include = True

        if not include:
            continue

        doc_status = "required"
        if slots.get("has_id_address_proof") == "yes" and rule["doc_key"] in ("photo_id_proof", "address_proof", "address_proof_fsc"):
            doc_status = "likely_ready"
        elif slots.get("has_id_address_proof") == "no" and rule["doc_key"] in ("photo_id_proof", "address_proof"):
            doc_status = "missing"
        elif slots.get("has_income_cert") == "no" and rule["doc_key"] == "income_cert_fsc":
            doc_status = "missing"
        elif slots.get("has_bank_passbook") == "no" and rule["doc_key"] == "bank_passbook":
            doc_status = "missing"

        checklist.append({
            "doc_key": rule["doc_key"],
            "label_en": rule["label_en"],
            "label_te": rule.get("label_te", rule["label_en"]),
            "label_hi": rule.get("label_hi", rule["label_en"]),
            "status": doc_status,
            "notes": rule.get("notes", ""),
        })

    # Readiness score: 70% from answered required questions, 30% from document readiness flags
    q_score = int((answered_required / required_count) * 70) if required_count > 0 else 70
    missing_docs_count = sum(1 for c in checklist if c["status"] == "missing")
    doc_score = 30 if (answered_required == required_count and missing_docs_count == 0) else (15 if missing_docs_count == 0 else 5)
    readiness_score = min(100, q_score + doc_score)

    next_step = "mock_summary" if not missing_fields else "details_check"
    case_status = "ready_for_review" if not missing_fields else "needs_info"

    return {
        "missing_fields": missing_fields,
        "checklist": checklist,
        "readiness_score": readiness_score,
        "next_step": next_step,
        "case_status": case_status,
    }


def build_mock_summary(case_obj, service) -> Dict[str, Any]:
    """Builds a clearly labeled mock preparation summary and official referral packet."""
    checklist = case_obj.checklist_json or []
    ready_docs = [d for d in checklist if d.get("status") != "missing"]
    missing_docs = [d for d in checklist if d.get("status") == "missing"]

    return {
        "is_mock_simulation": True,
        "submitted_to_govt": False,
        "official_eligibility_decision": False,
        "watermark": "DRAFT PREPARATION SUMMARY — NOT SUBMITTED TO ANY GOVERNMENT PORTAL",
        "referral_code": f"LG-REF-{case_obj.case_id}",
        "service_key": service.service_key,
        "service_title": service.title,
        "region": f"{service.region_city}, {service.region_state}",
        "collected_non_sensitive_details": case_obj.collected_slots_json,
        "readiness_score": case_obj.readiness_score,
        "ready_or_required_documents": [d["label_en"] for d in ready_docs],
        "missing_documents": [d["label_en"] for d in missing_docs],
        "official_sources": service.official_sources_json,
        "escalation_contacts": service.escalation_contacts_json,
        "next_official_steps": [
            "Verify every required original document before visiting MeeSeva or using the official portal.",
            "Do NOT share private Aadhaar/PAN/bank numbers inside third-party apps; enter them only on verified .gov.in portals or official counters.",
            "Official eligibility, fee assessment, and approval rest strictly with the competent government authority.",
        ],
    }


def generate_optional_ai_explanation(service, user_text: str, language_mode: str, next_question: Optional[Dict[str, Any]]) -> str:
    """
    Produces a plain-language conversational explanation clearly separate from verified facts.
    If OpenAI/Ollama is unavailable, safely uses a deterministic local explanation without pretending LLM output.
    """
    # Always keep a safe deterministic fallback ready (and test-friendly without external network dependency)
    next_prompt = ""
    if next_question:
        if language_mode == "te":
            next_prompt = next_question.get("prompt_te") or next_question.get("prompt_en", "")
        elif language_mode == "hi":
            next_prompt = next_question.get("prompt_hi") or next_question.get("prompt_en", "")
        elif language_mode == "te_en":
            next_prompt = next_question.get("prompt_te_en") or next_question.get("prompt_en", "")
        else:
            next_prompt = next_question.get("prompt_en", "")

    if language_mode == "te":
        base = f"మీరు '{service.title_te or service.title}' కోసం సహాయం కోరుతున్నట్లు గుర్తించబడింది. "
        if next_prompt:
            return base + f"దయచేసి ఈ వివరం చెప్పండి: {next_prompt}"
        return base + "మీ పత్రాల జాబితా మరియు మాక్ తయారీ సారాంశం సిద్ధంగా ఉన్నాయి."
    if language_mode == "hi":
        base = f"आप '{service.title_hi or service.title}' के लिए सहायता चाहते हैं। "
        if next_prompt:
            return base + f"कृपया यह विवरण बताएं: {next_prompt}"
        return base + "आपकी दस्तावेज़ सूची और मॉक तैयारी सारांश तैयार हैं।"
    if language_mode == "te_en":
        base = f"Meeru '{service.title}' kosam help aduguthunnaru. "
        if next_prompt:
            return base + f"Dayachesi idi cheppandi: {next_prompt}"
        return base + "Mee documents checklist mariyu mock summary ready ga unnai."

    base = f"I matched your request to **{service.title}** ({service.region_city}, {service.region_state}). "
    if next_prompt:
        return base + f"Next quick question: {next_prompt}"
    return base + "All minimum preparation questions are complete. Review your document checklist and draft mock summary below."
