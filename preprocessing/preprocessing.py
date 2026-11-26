
import cv2
import numpy as np


def load_image(image_path):
    """Load an image as grayscale."""
    image = cv2.imread(image_path, cv2.IMREAD_GRAYSCALE)

    if image is None:
        raise FileNotFoundError(
            f"Could not load image: {image_path}"
        )

    return image

def validate_image(image):
    """Validate grayscale image input."""
    if image is None:
        raise ValueError("Input image cannot be None.")

    if not isinstance(image, np.ndarray):
        raise TypeError("Input must be a NumPy array.")

    if image.size == 0:
        raise ValueError("Input image is empty.")

    if len(image.shape) != 2:
        raise ValueError("Input image must be grayscale.")

    if image.dtype != np.uint8:
        raise ValueError("Input image must use uint8 data type.")

def normalize_contrast(image):
    """Improve local contrast using CLAHE."""
    clahe = cv2.createCLAHE(
        clipLimit=2.0,
        tileGridSize=(8, 8)
    )
    return clahe.apply(image)


def remove_noise(image):
    """Reduce noise while preserving handwriting details."""
    return cv2.fastNlMeansDenoising(
        image,
        None,
        h=8,
        templateWindowSize=7,
        searchWindowSize=21
    )


def detect_skew_angle(image):
    """
    Estimate handwriting skew angle.
    Negative angle means the image should be rotated
    by the opposite angle to correct the skew.
    """
    _, binary = cv2.threshold(
        image,
        0,
        255,
        cv2.THRESH_BINARY_INV + cv2.THRESH_OTSU
    )

    coords = cv2.findNonZero(binary)

    if coords is None or len(coords) < 10:
        return 0.0

    angle = cv2.minAreaRect(coords)[-1]

    if angle > 45:
        angle -= 90
    elif angle < -45:
        angle += 90

    return float(angle)


def deskew_image(image, max_angle=15.0):
    """Rotate image to correct small handwriting skew."""
    validate_image(image)
    angle = detect_skew_angle(image)

    if abs(angle) < 0.3 or abs(angle) > max_angle:
        return image.copy(), 0.0

    height, width = image.shape[:2]
    center = (width // 2, height // 2)

    matrix = cv2.getRotationMatrix2D(
        center,
        angle,
        1.0
    )

    corrected = cv2.warpAffine(
        image,
        matrix,
        (width, height),
        flags=cv2.INTER_CUBIC,
        borderMode=cv2.BORDER_CONSTANT,
        borderValue=255
    )

    return corrected, angle


def binarize_image(image, block_size=41, constant=12):
    """Convert grayscale image to binary using adaptive thresholding."""

    validate_image(image)

    if block_size < 3 or block_size % 2 == 0:
        raise ValueError(
            "block_size must be an odd number greater than or equal to 3."
        )

    result = cv2.adaptiveThreshold(
        image,
        255,
        cv2.ADAPTIVE_THRESH_GAUSSIAN_C,
        cv2.THRESH_BINARY,
        block_size,
        constant
    )

    return result

def preprocess_image(image, method="original", return_skew=False):
    """
    Apply preprocessing to grayscale image.

    Supported methods:
    original
    contrast
    binarization
    contrast_binarization
    deskew
    deskew_contrast_binarization
    """

    validate_image(image)

    allowed_methods = (
        "original",
        "contrast",
        "binarization",
        "contrast_binarization",
        "deskew",
        "deskew_contrast_binarization",
    )

    if method not in allowed_methods:
        raise ValueError(f"Unknown method: {method}")

    skew_angle = 0.0
    processed = image.copy()

    # Deskew hanya dilakukan jika metode memintanya.
    if method in (
        "deskew",
        "deskew_contrast_binarization",
    ):
        processed, skew_angle = deskew_image(
            processed,
            max_angle=15.0,
        )

    if method in ("contrast", "contrast_binarization",
                  "deskew_contrast_binarization"):
        processed = normalize_contrast(processed)

    if method in ("binarization", "contrast_binarization",
                  "deskew_contrast_binarization"):
        processed = binarize_image(processed)

    if return_skew:
        return processed, skew_angle

    return processed
 
def save_preprocessed_image(image, output_path):
    """Save a preprocessed image."""
    import os

    output_dir = os.path.dirname(output_path)

    if output_dir:
        os.makedirs(output_dir, exist_ok=True)

    success = cv2.imwrite(output_path, image)

    if not success:
        raise IOError(
            f"Failed to save image: {output_path}"
        )

    return output_path
