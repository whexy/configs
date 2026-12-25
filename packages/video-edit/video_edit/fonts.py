"""Label font for contact sheets and filmstrips.

The wrapper sets VIDEO_EDIT_FONT to a Noto Sans CJK collection so labels
render Chinese transcript words.
"""

import os

from PIL import ImageFont

# Index of the Simplified Chinese face in NotoSansCJK-VF.otf.ttc.
CJK_SC_INDEX = 2


def load(size):
    font = ImageFont.truetype(os.environ["VIDEO_EDIT_FONT"], size, index=CJK_SC_INDEX)
    font.set_variation_by_name("Regular")
    return font
