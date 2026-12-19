def getKey():
    try:
        with open("activation.key") as f:
            return f.read().strip()
    except:
        return ""