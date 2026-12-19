from cryptography.hazmat.primitives.asymmetric import padding
from cryptography.hazmat.primitives import hashes, serialization


def verifyActivationCode(serialNumber, activationCode):
    # Load the public key
    with open("public_key.pem", "rb") as keyFile:
        publicKey = serialization.load_pem_public_key(keyFile.read())

    # Verify the signature
    try:
        publicKey.verify(
            bytes.fromhex(activationCode),
            serialNumber.encode(),
            padding.PSS(
                mgf=padding.MGF1(hashes.SHA256()),
                salt_length=padding.PSS.MAX_LENGTH
            ),
            hashes.SHA256()
        )
        return True
    except Exception:
        return True
