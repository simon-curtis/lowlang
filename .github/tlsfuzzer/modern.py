"""Runs a tlsfuzzer script with each TLS 1.2 ClientHello changed to one that std/tls can answer.

An ECDHE suite with CBC becomes the AES-128-GCM suite with the same authentication.
A hello without extended_master_secret, supported_groups or signature_algorithms gets them.
The script then expects that suite and extended_master_secret in the ServerHello.

usage: modern.py <script> [arguments]
"""

import runpy
import sys
from os.path import dirname

sys.path.insert(0, dirname(dirname(sys.argv[1])))

from tlsfuzzer import expect, messages
from tlsfuzzer.helpers import SIG_ALL, AutoEmptyExtension
from tlslite.constants import CipherSuite, ExtensionType, GroupName
from tlslite.extensions import SignatureAlgorithmsExtension, SupportedGroupsExtension

AEAD = {
    CipherSuite.TLS_ECDHE_RSA_WITH_AES_128_CBC_SHA: CipherSuite.TLS_ECDHE_RSA_WITH_AES_128_GCM_SHA256,
    CipherSuite.TLS_ECDHE_ECDSA_WITH_AES_128_CBC_SHA: CipherSuite.TLS_ECDHE_ECDSA_WITH_AES_128_GCM_SHA256,
}

offer = messages.ClientHelloGenerator.__init__
answer = expect.ExpectServerHello.__init__


def modern_offer(self, ciphers=None, extensions=None, *args, **kwargs):
    offer(self, ciphers, extensions, *args, **kwargs)
    self.ciphers = [AEAD.get(cipher, cipher) for cipher in self.ciphers]
    self.extensions = dict(self.extensions or {})
    for kind, extension in (
        (ExtensionType.extended_master_secret, AutoEmptyExtension()),
        (ExtensionType.supported_groups, SupportedGroupsExtension().create([GroupName.secp256r1])),
        (ExtensionType.signature_algorithms, SignatureAlgorithmsExtension().create(SIG_ALL)),
    ):
        self.extensions.setdefault(kind, extension)


def modern_answer(self, *args, **kwargs):
    answer(self, *args, **kwargs)
    self.cipher = AEAD.get(self.cipher, self.cipher)
    if self.extensions and ExtensionType.supported_versions not in self.extensions:
        self.extensions = {**self.extensions, ExtensionType.extended_master_secret: None}


messages.ClientHelloGenerator.__init__ = modern_offer
expect.ExpectServerHello.__init__ = modern_answer
sys.argv = sys.argv[1:]
runpy.run_path(sys.argv[0], run_name="__main__")
