"""What the Cloud Storage adapter sends for a delete. Runs without the emulators.

The Storage emulator ignores `generation` and `ifGenerationMatch` on a delete (it removes the live object whatever
generation is named), so the "an older event must not delete a newer upload" behavior cannot be shown there. Cloud Storage
itself honors both. This test pins down that the adapter asks for exactly the triggering generation; the behavior on the
real service is part of the Issue's single test on the real project.
"""
from __future__ import annotations

import pytest
import requests
from google.api_core import exceptions as gexc
from google.cloud import storage
from google.auth.credentials import AnonymousCredentials

from adapters import CloudStorageAudio

pytestmark = pytest.mark.no_emulator


class RecordingSession(requests.Session):
    """Stands in for the network: records each request and answers with a fixed status."""

    def __init__(self, status: int = 204):
        super().__init__()
        self.status = status
        self.is_mtls = False  # the Google client asks its session this
        self.urls: list[tuple[str, str]] = []

    def request(self, method, url, **kwargs):
        self.urls.append((method, url))
        response = requests.Response()
        response.status_code = self.status
        response.request = requests.Request(method, url).prepare()
        response._content = b"{}"
        response.headers["Content-Type"] = "application/json"
        return response


def audio_with(session):
    client = storage.Client(project="demo-amphion", credentials=AnonymousCredentials(), _http=session)
    return CloudStorageAudio(client)


def test_delete_names_the_triggering_generation():
    session = RecordingSession()
    audio_with(session).delete("bucket", "uploads/u/s", "1796839519900")
    ((method, url),) = [call for call in session.urls if call[0] == "DELETE"]
    assert "generation=1796839519900" in url
    assert "ifGenerationMatch=1796839519900" in url


@pytest.mark.parametrize("status", [404, 412])
def test_delete_of_a_replaced_or_missing_object_is_not_an_error(status):
    audio_with(RecordingSession(status)).delete("bucket", "uploads/u/s", "1")


def test_other_delete_errors_surface():
    with pytest.raises(gexc.Forbidden):
        audio_with(RecordingSession(403)).delete("bucket", "uploads/u/s", "1")
