from django.test import TestCase, override_settings
from django.contrib.auth import get_user_model
from rest_framework.test import APIClient
from rest_framework import status
from unittest.mock import patch, MagicMock

from laws.models import Category, Law, LegalSection

User = get_user_model()


class AssistantChatEndpointTests(TestCase):
    def setUp(self):
        self.client = APIClient()
        self.user = User.objects.create_user(
            username="testuser",
            email="test@example.com",
            password="testpassword123",
        )
        self.client.force_authenticate(user=self.user)

        self.crim_cat = Category.objects.create(name="Criminal Law")
        self.tech_cat = Category.objects.create(name="Cyber & Tech Law")

        self.bns = Law.objects.create(
            name="Bharatiya Nyaya Sanhita, 2023",
            short_name="BNS 2023",
            category=self.crim_cat,
            year=2023,
            status="current",
        )
        self.it_act = Law.objects.create(
            name="Information Technology Act, 2000",
            short_name="IT Act",
            category=self.tech_cat,
            year=2000,
            status="current",
        )

        self.theft_section = LegalSection.objects.create(
            law=self.bns,
            section_number="Section 303",
            title="Theft",
            simple_explanation="Taking movable property dishonestly without consent.",
            legal_text="Section 303...",
            keywords="theft, stole, phone theft, stealing, laptop theft, wallet, property, dishonest, bns 303",
            status="current",
        )

        self.it_section_43 = LegalSection.objects.create(
            law=self.it_act,
            section_number="Section 43",
            title="Penalty and compensation for damage to computer system",
            simple_explanation="Accessing, downloading, or copying data from a computer without permission.",
            legal_text="Section 43...",
            keywords="computer, access, hacking, data, download, damage, it act",
            status="current",
        )

    def test_unauthenticated_request_rejected(self):
        self.client.logout()
        res = self.client.post("/api/assistant/chat/", {"message": "laptop laws"})
        self.assertEqual(res.status_code, status.HTTP_401_UNAUTHORIZED)

    @override_settings(OPENAI_API_KEY="")
    def test_no_openai_key_returns_503(self):
        res = self.client.post("/api/assistant/chat/", {"message": "laptop laws"})
        self.assertEqual(res.status_code, status.HTTP_503_SERVICE_UNAVAILABLE)
        self.assertEqual(res.data.get("error"), "assistant_unavailable")

    @override_settings(OPENAI_API_KEY="test-key-mock")
    @patch("assistant.views.OpenAI")
    def test_laptop_laws_does_not_return_theft(self, mock_openai_cls):
        mock_client = MagicMock()
        mock_openai_cls.return_value = mock_client
        mock_completion = MagicMock()
        mock_choice = MagicMock()
        mock_choice.message.content = (
            "### Quick Answer\nLaptop laws in India primarily involve the IT Act, 2000...\n\n"
            "### Explanation\nCovers unauthorized access, cyber offences, and data privacy.\n\n"
            "### Applicable Law\nInformation Technology Act, 2000 Section 43."
        )
        mock_completion.choices = [mock_choice]
        mock_client.chat.completions.create.return_value = mock_completion

        res = self.client.post("/api/assistant/chat/", {"message": "laptop laws", "language": "en"})
        self.assertEqual(res.status_code, status.HTTP_200_OK)

        # Inspect the messages sent to OpenAI in the mock call
        call_kwargs = mock_client.chat.completions.create.call_args[1]
        sent_messages = call_kwargs["messages"]
        system_content = sent_messages[0]["content"]

        # Theft should NOT be in the verified sections grounding context for "laptop laws"
        self.assertNotIn("Section 303 - Theft", system_content)
        # IT Act should be retrieved
        self.assertIn("IT Act", system_content)

    @override_settings(OPENAI_API_KEY="test-key-mock")
    @patch("assistant.views.OpenAI")
    def test_stolen_laptop_retrieves_theft_and_it_act(self, mock_openai_cls):
        mock_client = MagicMock()
        mock_openai_cls.return_value = mock_client
        mock_completion = MagicMock()
        mock_choice = MagicMock()
        mock_choice.message.content = "### Quick Answer\nIf your laptop was stolen, file a theft FIR..."
        mock_completion.choices = [mock_choice]
        mock_client.chat.completions.create.return_value = mock_completion

        res = self.client.post("/api/assistant/chat/", {"message": "my laptop was stolen from library", "language": "en"})
        self.assertEqual(res.status_code, status.HTTP_200_OK)

        call_kwargs = mock_client.chat.completions.create.call_args[1]
        system_content = call_kwargs["messages"][0]["content"]
        self.assertIn("Section 303 - Theft", system_content)
