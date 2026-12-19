import subprocess

def isConnectedToWiFi():
    try:
        # Get the output of the 'iwgetid' command
        output = subprocess.check_output(["iwgetid", "-r"]).decode().strip()
        
        if output:
            print(f"Connected to Wi-Fi network: {output}")
            return True
        else:
            print("Not connected to any Wi-Fi network.")
            return False
    except subprocess.CalledProcessError:
        print("Not connected to any Wi-Fi network.")
        return False
    except FileNotFoundError:
        print("iwgetid command not found. Please install the wireless tools package.")
        return False

if __name__ == "__main__":
    # Example usage
    isConnectedToWiFi()