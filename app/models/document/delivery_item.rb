# 提出に入れた書類(交差エンティティ)。#117
class Document::DeliveryItem < ApplicationRecord
  belongs_to :delivery, class_name: "Document::Delivery"
  belongs_to :document
end
