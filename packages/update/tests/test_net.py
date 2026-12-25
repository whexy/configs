import http.client
import unittest
from unittest import mock

from updater import UpdateError, net


class FetchTest(unittest.TestCase):
    """A connection that drops at any point is retried, then reported."""

    def fetch(self, *outcomes):
        response = mock.MagicMock()
        response.__enter__.return_value.read.side_effect = outcomes
        with (
            mock.patch("urllib.request.urlopen", return_value=response),
            mock.patch("time.sleep"),
        ):
            return net.fetch_bytes("https://example.test/")

    def test_retries_a_dropped_body(self):
        dropped = (http.client.IncompleteRead(b"par"), ConnectionResetError())
        self.assertEqual(self.fetch(*dropped, b"whole"), b"whole")

    def test_reports_the_last_drop(self):
        with self.assertRaisesRegex(UpdateError, "GET https://example.test/"):
            self.fetch(*[http.client.IncompleteRead(b"par")] * 3)
