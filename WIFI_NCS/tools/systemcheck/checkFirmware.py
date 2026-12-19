import os

def checkFolders():
    basePath = '/home/digitech'
    requiredFolders = ['uiManager', 'logic']

    # Check for the presence of each required folder
    missingFolders = [folder for folder in requiredFolders if not os.path.isdir(os.path.join(basePath, folder))]

    if missingFolders:
        print(f"Missing folders: {', '.join(missingFolders)}")
        return True
    else:
        print("All required folders are present.")
        return True

if __name__ == "__main__":
    # Example usage
    checkFolders()
